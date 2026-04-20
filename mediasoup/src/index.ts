import "dotenv/config";
import express from "express";
import jwt from "jsonwebtoken";
import { WebSocketServer } from "ws";
import * as mediasoup from "mediasoup";
import os from "node:os";
import type { Worker, WebRtcServer, Router, WebRtcTransport, Producer, Consumer, DataProducer } from 'mediasoup/types';
import { getLocalIp, clone } from './utils.js';
import { Peer } from './Peer.js';
import { Room } from './Room.js';

const app = express();
const LOCAL_IP = getLocalIp();

const config = {
  apiPort: Number(process.env.API_PORT || 3000),
  wsPort: Number(process.env.WS_PORT || 3001),
  announcedIp: LOCAL_IP,
  jwtSecret: process.env.JWT_SECRET || "change-me-local-secret",
  rtcMinPort: Number(process.env.RTC_MIN_PORT || 10000),
  rtcMaxPort: Number(process.env.RTC_MAX_PORT || 10100),
  numWorkers: Math.max(1, os.cpus().length),
  mediaCodecs: [
    { kind: "audio", mimeType: "audio/opus", clockRate: 48000, channels: 2 },
    { kind: "video", mimeType: "video/VP8", clockRate: 90000 },
  ] as mediasoup.types.RtpCodecCapability[],
  webRtcServerOptions: {
    listenInfos: [
      {
        protocol: 'udp',
        ip: '0.0.0.0',
        announcedAddress: LOCAL_IP,
        port: 44444,
      },
      {
        protocol: 'tcp',
        ip: '0.0.0.0',
        announcedAddress: LOCAL_IP,
        port: 44444,
      },
    ],
  } as mediasoup.types.WebRtcServerOptions,
};

app.get("/health", (_req, res) => res.json({ ok: true, announcedIp: config.announcedIp }));
app.listen(config.apiPort, () => console.log(`API on ${config.apiPort}`));

const workers: { worker: Worker, webRtcServer: WebRtcServer }[] = [];

async function startMediasoup() {
  for (let i = 0; i < config.numWorkers; i++) {
    const worker = await mediasoup.createWorker({
      rtcMinPort: config.rtcMinPort,
      rtcMaxPort: config.rtcMaxPort,
      logLevel: "debug",
      logTags: ["info", "ice", "dtls", "rtp", "srtp", "rtcp"]
    });

    const webRtcServerOptions = clone(config.webRtcServerOptions);
    for (const listenInfo of webRtcServerOptions.listenInfos) {
      listenInfo.port! += i;
    }

    const webRtcServer = await worker.createWebRtcServer(webRtcServerOptions);
    workers.push({ worker, webRtcServer });
  }
}

await startMediasoup();

const rooms = new Map<string, Room>();
let nextWorkerIndex = 0;

async function getOrCreateRoom(roomId: string): Promise<Room> {
  if (rooms.has(roomId)) return rooms.get(roomId)!;
  
  const { worker, webRtcServer } = workers[nextWorkerIndex % workers.length];
  nextWorkerIndex += 1;
  
  const router = await worker.createRouter({ mediaCodecs: config.mediaCodecs });
  const room = await Room.create(roomId, router, webRtcServer);
  rooms.set(roomId, room);
  return room;
}

const wss = new WebSocketServer({ port: config.wsPort });

wss.on("connection", (ws) => {
  const peerId = Math.random().toString(36).slice(2);
  const peer = new Peer(peerId, ws);

  ws.on("message", async (raw) => {
    let msg;
    try {
      msg = JSON.parse(raw.toString());
      const { action, requestId, data } = msg;

      if (action === "joinRoom") {
        const { roomId, role, token } = data || {};
        console.log(`[joinRoom] peerId:${peer.id} roomId:${roomId} role:${role}`);
        
        // Prototype Logic: Verify token only if provided, or if in a production-like environment
        if (token && token.length > 0) {
          try {
            jwt.verify(token, config.jwtSecret);
          } catch (e) {
            return peer.send("error", requestId, { message: "Invalid access token" });
          }
        } else {
          console.log(`[AUTH] Peer ${peer.id} joined as Guest (No token provided)`);
        }
        
        const room = await getOrCreateRoom(roomId);
        peer.state.role = role;
        room.addPeer(peer);
        
        peer.send("routerRtpCapabilities", requestId, { 
          rtpCapabilities: room.router.rtpCapabilities,
          peerId: peer.id
        });
        room.broadcast("viewerCount", { roomId, count: room.peers.size });
        return;
      }

      const room = rooms.get(peer.state.roomId || "");
      if (!room) return peer.send("error", requestId, { message: "Room not found" });

      if (action === "listProducers") {
        const producers = Array.from(room.peers.values()).flatMap(p => p.serializeProducers());
        return peer.send("producerList", requestId, { producers });
      }

      if (action === "createTransport") {
        const transport = await room.router.createWebRtcTransport({
          webRtcServer: room.webRtcServer,
          enableUdp: true,
          enableTcp: true,
          preferUdp: true,
          enableSctp: true,
          initialAvailableOutgoingBitrate: 1000000,
          appData: { direction: data.direction }
        });
        peer.addTransport(transport);
        return peer.send("transportCreated", requestId, {
          id: transport.id,
          iceParameters: transport.iceParameters,
          iceCandidates: transport.iceCandidates,
          dtlsParameters: transport.dtlsParameters,
          sctpParameters: transport.sctpParameters
        });
      }

      if (action === "connectTransport") {
        const transport = peer.getTransport(data.transportId);
        if (!transport) return peer.send("error", requestId, { message: "Transport not found" });
        await transport.connect({ dtlsParameters: data.dtlsParameters });
        return peer.send("transportConnected", requestId, { transportId: transport.id });
      }

      if (action === "produce") {
        const transport = peer.getTransport(data.transportId);
        if (!transport) return peer.send("error", requestId, { message: "Transport not found" });
        const producer = await transport.produce({ 
          kind: data.kind, 
          rtpParameters: data.rtpParameters, 
          appData: { peerId: peer.id } 
        });
        peer.addProducer(producer);
        
        await room.addProducerToObservers(producer);
        
        room.broadcast("newProducer", { 
          producerId: producer.id, 
          kind: producer.kind, 
          peerId: peer.id 
        }, peer.id);
        
        return peer.send("produced", requestId, { producerId: producer.id });
      }

      if (action === "consume") {
        const transport = peer.getTransport(data.transportId);
        if (!transport) return peer.send("error", requestId, { message: "Transport not found" });
        
        let targetProducer;
        for (const p of room.peers.values()) {
          targetProducer = p.getProducer(data.producerId);
          if (targetProducer) break;
        }

        if (!targetProducer) return peer.send("error", requestId, { message: "Producer not found" });
        
        if (!room.router.canConsume({ producerId: targetProducer.id, rtpCapabilities: data.rtpCapabilities })) {
          return peer.send("error", requestId, { message: "Cannot consume producer" });
        }
        
        const consumer = await transport.consume({ 
          producerId: targetProducer.id, 
          rtpCapabilities: data.rtpCapabilities, 
          paused: true 
        });
        peer.addConsumer(consumer);
        
        return peer.send("consumed", requestId, {
          consumerId: consumer.id,
          producerId: targetProducer.id,
          kind: consumer.kind,
          rtpParameters: consumer.rtpParameters
        });
      }

      if (action === "produceData") {
        const transport = peer.getTransport(data.transportId);
        if (!transport) return peer.send("error", requestId, { message: "Transport not found" });
        const dataProducer = await transport.produceData({
          label: data.label,
          protocol: data.protocol,
          appData: { peerId: peer.id }
        });
        peer.addDataProducer(dataProducer);

        // Phase 3: Bot interaction - bot consumes peer's data for echo logic
        if (room.bot) {
          await room.bot.consumeData(dataProducer, peer);
        }

        // Broadcast new DataProducer to all other peers in the room
        room.broadcast("newDataProducer", {
          dataProducerId: dataProducer.id,
          peerId: peer.id,
          label: dataProducer.label,
          protocol: dataProducer.protocol
        }, peer.id);

        return peer.send("dataProduced", requestId, { dataProducerId: dataProducer.id });
      }

      if (action === "consumeData") {
        const transport = peer.getTransport(data.transportId);
        if (!transport) return peer.send("error", requestId, { message: "Transport not found" });

        let targetDataProducer;
        for (const p of room.peers.values()) {
          targetDataProducer = p.getDataProducer(data.dataProducerId);
          if (targetDataProducer) break;
        }

        if (!targetDataProducer) return peer.send("error", requestId, { message: "DataProducer not found" });

        const dataConsumer = await transport.consumeData({
          dataProducerId: targetDataProducer.id
        });
        peer.addDataConsumer(dataConsumer);

        return peer.send("dataConsumed", requestId, {
          dataConsumerId: dataConsumer.id,
          dataProducerId: targetDataProducer.id,
          sctpStreamParameters: dataConsumer.sctpStreamParameters,
          label: dataConsumer.label,
          protocol: dataConsumer.protocol
        });
      }

      if (action === "chatMessage") {
        const { text, senderName } = data || {};
        if (!text) return peer.send("error", requestId, { message: "Missing text" });
        // Relay to every peer in the room (including back to sender for confirmation)
        room.broadcast("chatMessage", {
          peerId: peer.id,
          senderName: senderName ?? "Guest",
          text,
          timestamp: Date.now()
        });
        return peer.send("chatSent", requestId, { ok: true });
      }

      if (action === "resumeConsumer") {
        const consumer = peer.getConsumer(data.consumerId);
        if (!consumer) return peer.send("error", requestId, { message: "Consumer not found" });
        await consumer.resume();
        return peer.send("consumerResumed", requestId, { consumerId: consumer.id });
      }

      if (action === "pauseProducer") {
        const producer = peer.getProducer(data.producerId);
        if (!producer) return peer.send("error", requestId, { message: "Producer not found" });
        await producer.pause();
        
        room.broadcast("producerPaused", { 
          producerId: producer.id, 
          peerId: peer.id 
        }, peer.id);

        return peer.send("producerPaused", requestId, { producerId: producer.id });
      }

      if (action === "resumeProducer") {
        const producer = peer.getProducer(data.producerId);
        if (!producer) return peer.send("error", requestId, { message: "Producer not found" });
        await producer.resume();

        room.broadcast("producerResumed", { 
          producerId: producer.id, 
          peerId: peer.id 
        }, peer.id);

        return peer.send("producerResumed", requestId, { producerId: producer.id });
      }

      if (action === "closeProducer") {
        const producer = peer.getProducer(data.producerId);
        if (!producer) return peer.send("error", requestId, { message: "Producer not found" });
        
        producer.close();
        peer.removeProducer(producer.id);
        
        room.broadcast("producerClosed", { 
          producerId: producer.id, 
          peerId: peer.id 
        }, peer.id);

        return peer.send("producerClosed", requestId, { producerId: producer.id });
      }

      if (action === "leaveRoom") {
        ws.close();
        return;
      }

      peer.send("error", requestId, { message: `Unknown action: ${action}` });
    } catch (err: any) {
      console.error(`[ERROR] peerId:${peer.id} action:${msg?.action} error:${err.message}`);
      peer.send("error", null, { message: err.message || "unknown error" });
    }
  });

  ws.on("close", () => {
    console.log(`[socket closed] peerId:${peer.id} roomId:${peer.state.roomId}`);
    const roomId = peer.state.roomId;
    if (roomId) {
      const room = rooms.get(roomId);
      if (room) {
        room.removePeer(peer.id);
        
        // Finalize: If room is empty, destroy it to prevent "Ghost" broadcasters
        if (room.peers.size === 0) {
          console.log(`[room cleanup] Room ${roomId} is empty. Closing...`);
          room.close();
          rooms.delete(roomId);
        } else {
          room.broadcast("viewerCount", { roomId: room.id, count: room.peers.size });
          
          // Notify others about all producers this peer was broadcasting
          peer.producers.forEach(producer => {
            room.broadcast("producerClosed", { 
              producerId: producer.id, 
              peerId: peer.id 
            }, peer.id);
          });
        }
      }
    }
    peer.close();
  });
});

console.log(`WS on ${config.wsPort}`);
