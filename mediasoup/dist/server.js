import "dotenv/config";
import express from "express";
import jwt from "jsonwebtoken";
import { WebSocketServer } from "ws";
import * as mediasoup from "mediasoup";
import os from "node:os";
const app = express();
function getLocalIp() {
    const ifaces = os.networkInterfaces();
    for (const name of Object.keys(ifaces)) {
        for (const iface of ifaces[name]) {
            if (iface.family === 'IPv4' && !iface.internal) {
                return iface.address;
            }
        }
    }
    return '127.0.0.1';
}
const LOCAL_IP = getLocalIp();
console.log(`[Config] Automatically detected LAN IP: ${LOCAL_IP}`);
const config = {
    apiPort: Number(process.env.API_PORT || 3000),
    wsPort: Number(process.env.WS_PORT || 3001),
    // Use the automatically detected IP for WebRTC candidates.
    announcedIp: LOCAL_IP,
    jwtSecret: process.env.JWT_SECRET || "change-me-local-secret",
    rtcMinPort: Number(process.env.RTC_MIN_PORT || 10000),
    rtcMaxPort: Number(process.env.RTC_MAX_PORT || 10100),
    numWorkers: Math.max(1, os.cpus().length),
    mediaCodecs: [
        { kind: "audio", mimeType: "audio/opus", clockRate: 48000, channels: 2 },
        { kind: "video", mimeType: "video/VP8", clockRate: 90000 },
        { kind: "video", mimeType: "video/H264", clockRate: 90000, parameters: { "packetization-mode": 1, "profile-level-id": "42e01f", "level-asymmetry-allowed": 1 } }
    ]
};
app.get("/health", (_req, res) => res.json({ ok: true, announcedIp: config.announcedIp }));
app.listen(config.apiPort, () => console.log(`API on ${config.apiPort}`));
const workers = [];
for (let i = 0; i < config.numWorkers; i++) {
    const worker = await mediasoup.createWorker({
        rtcMinPort: config.rtcMinPort,
        rtcMaxPort: config.rtcMaxPort,
        logLevel: "debug",
        logTags: ["info", "ice", "dtls", "rtp", "srtp", "rtcp"]
    });
    workers.push(worker);
}
const rooms = new Map();
let nextWorkerIndex = 0;
async function getOrCreateRoom(roomId) {
    if (rooms.has(roomId))
        return rooms.get(roomId);
    const worker = workers[nextWorkerIndex % workers.length];
    nextWorkerIndex += 1;
    const router = await worker.createRouter({ mediaCodecs: config.mediaCodecs });
    const room = { id: roomId, router, peers: new Map(), producers: new Map() };
    rooms.set(roomId, room);
    return room;
}
async function createWebRtcTransport(router) {
    return router.createWebRtcTransport({
        listenIps: [{ ip: "0.0.0.0", announcedIp: config.announcedIp }],
        enableUdp: true,
        enableTcp: true,
        preferUdp: true,
        enableSctp: true,
        initialAvailableOutgoingBitrate: 1000000,
        maxSctpMessageSize: 262144
    });
}
function reply(ws, action, requestId, data) {
    ws.send(JSON.stringify({ action, requestId, data }));
}
function emit(ws, action, data) {
    ws.send(JSON.stringify({ action, requestId: null, data }));
}
function broadcast(room, action, data, exceptPeerId = null) {
    for (const peer of room.peers.values()) {
        if (exceptPeerId && peer.state.peerId === exceptPeerId)
            continue;
        emit(peer.ws, action, data);
    }
}
function publicProducerInfo(producer) {
    return { producerId: producer.id, kind: producer.kind, peerId: producer.appData?.peerId ?? null };
}
const wss = new WebSocketServer({ port: config.wsPort });
wss.on("connection", (ws) => {
    const state = { peerId: Math.random().toString(36).slice(2), roomId: null, role: null, transports: new Map(), producers: new Map(), consumers: new Map() };
    ws.on("message", async (raw) => {
        try {
            const msg = JSON.parse(raw.toString());
            const { action, requestId, data } = msg;
            if (action === "joinRoom") {
                const { roomId, role, token } = data || {};
                console.log(`[joinRoom] peerId:${state.peerId} roomId:${roomId} role:${role}`);
                jwt.verify(token, config.jwtSecret);
                const room = await getOrCreateRoom(roomId);
                state.roomId = roomId;
                state.role = role;
                room.peers.set(state.peerId, { ws, state });
                reply(ws, "routerRtpCapabilities", requestId, { rtpCapabilities: room.router.rtpCapabilities });
                broadcast(room, "viewerCount", { roomId, count: room.peers.size });
                return;
            }
            const room = rooms.get(state.roomId);
            if (!room)
                return reply(ws, "error", requestId, { message: "Room not found" });
            if (action === "listProducers") {
                return reply(ws, "producerList", requestId, { producers: Array.from(room.producers.values()).map(publicProducerInfo) });
            }
            if (action === "createTransport") {
                console.log(`[createTransport] peerId:${state.peerId} direction:${data.direction}`);
                const transport = await createWebRtcTransport(room.router);
                state.transports.set(transport.id, transport);
                return reply(ws, "transportCreated", requestId, {
                    id: transport.id,
                    iceParameters: transport.iceParameters,
                    iceCandidates: transport.iceCandidates,
                    dtlsParameters: transport.dtlsParameters,
                    sctpParameters: transport.sctpParameters
                });
            }
            if (action === "connectTransport") {
                console.log(`[connectTransport] peerId:${state.peerId} transportId:${data.transportId} dtlsFingerprint:${data.dtlsParameters?.fingerprints?.[0]?.value?.slice(-8)}...`);
                const transport = state.transports.get(data.transportId);
                if (!transport)
                    return reply(ws, "error", requestId, { message: "Transport not found - Session may have reset" });
                await transport.connect({ dtlsParameters: data.dtlsParameters });
                return reply(ws, "transportConnected", requestId, { transportId: transport.id });
            }
            if (action === "produce") {
                console.log(`[produce] peerId:${state.peerId} kind:${data.kind}`);
                const transport = state.transports.get(data.transportId);
                const producer = await transport.produce({ kind: data.kind, rtpParameters: data.rtpParameters, appData: { peerId: state.peerId } });
                state.producers.set(producer.id, producer);
                room.producers.set(producer.id, producer);
                broadcast(room, "newProducer", publicProducerInfo(producer), state.peerId);
                return reply(ws, "produced", requestId, { producerId: producer.id });
            }
            if (action === "consume") {
                console.log(`[consume] peerId:${state.peerId} producerId:${data.producerId}`);
                const transport = state.transports.get(data.transportId);
                const producer = room.producers.get(data.producerId);
                if (!producer)
                    return reply(ws, "error", requestId, { message: "Producer not found" });
                if (!room.router.canConsume({ producerId: producer.id, rtpCapabilities: data.rtpCapabilities })) {
                    return reply(ws, "error", requestId, { message: "Cannot consume producer" });
                }
                const consumer = await transport.consume({ producerId: producer.id, rtpCapabilities: data.rtpCapabilities, paused: true });
                state.consumers.set(consumer.id, consumer);
                return reply(ws, "consumed", requestId, {
                    consumerId: consumer.id,
                    producerId: producer.id,
                    kind: consumer.kind,
                    rtpParameters: consumer.rtpParameters
                });
            }
            if (action === "resumeConsumer") {
                console.log(`[resumeConsumer] peerId:${state.peerId} consumerId:${data.consumerId}`);
                const consumer = state.consumers.get(data.consumerId);
                if (!consumer)
                    return reply(ws, "error", requestId, { message: "Consumer not found - Session may have reset" });
                await consumer.resume();
                return reply(ws, "consumerResumed", requestId, { consumerId: consumer.id });
            }
            if (action === "leaveRoom") {
                ws.close();
                return;
            }
            reply(ws, "error", requestId, { message: `Unknown action: ${action}` });
        }
        catch (err) {
            console.error(`[ERROR] peerId:${state.peerId} action:${msg?.action} error:${err.message}`);
            try {
                ws.send(JSON.stringify({ action: "error", requestId: null, data: { message: err.message || "unknown error" } }));
            }
            catch { }
        }
    });
    ws.on("close", () => {
        console.log(`[socket closed] peerId:${state.peerId} roomId:${state.roomId}`);
        const room = rooms.get(state.roomId);
        if (!room)
            return;
        for (const consumer of state.consumers.values())
            consumer.close();
        for (const producer of state.producers.values()) {
            producer.close();
            room.producers.delete(producer.id);
            broadcast(room, "producerClosed", { producerId: producer.id }, state.peerId);
        }
        for (const transport of state.transports.values())
            transport.close();
        room.peers.delete(state.peerId);
        broadcast(room, "viewerCount", { roomId: state.roomId, count: room.peers.size });
    });
});
console.log(`WS on ${config.wsPort}`);
//# sourceMappingURL=server.js.map