import { WebSocket } from 'ws';
import * as mediasoup from 'mediasoup';
import type { 
  WebRtcTransport, 
  Producer, 
  Consumer, 
  DataProducer,
  DataConsumer,
  RtpCapabilities, 
  RtpParameters, 
  DtlsParameters 
} from 'mediasoup/types';

export interface PeerState {
  peerId: string;
  roomId: string | null;
  role: string | null;
}

export class Peer {
  public id: string;
  public ws: WebSocket;
  public state: PeerState;
  
  public transports: Map<string, WebRtcTransport> = new Map();
  public producers: Map<string, Producer> = new Map();
  public consumers: Map<string, Consumer> = new Map();
  public dataProducers: Map<string, DataProducer> = new Map();
  public dataConsumers: Map<string, DataConsumer> = new Map();

  constructor(peerId: string, ws: WebSocket) {
    this.id = peerId;
    this.ws = ws;
    this.state = {
      peerId,
      roomId: null,
      role: null
    };
  }

  public send(action: string, requestId: string | null, data: any) {
    if (this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify({ action, requestId, data }));
    }
  }

  public addTransport(transport: WebRtcTransport) {
    this.transports.set(transport.id, transport);
  }

  public getTransport(transportId: string) {
    return this.transports.get(transportId);
  }

  public removeTransport(transportId: string) {
    this.transports.delete(transportId);
  }

  public addProducer(producer: Producer) {
    this.producers.set(producer.id, producer);
  }

  public getProducer(producerId: string) {
    return this.producers.get(producerId);
  }

  public removeProducer(producerId: string) {
    this.producers.delete(producerId);
  }

  public addConsumer(consumer: Consumer) {
    this.consumers.set(consumer.id, consumer);
  }

  public getConsumer(consumerId: string) {
    return this.consumers.get(consumerId);
  }

  public removeConsumer(consumerId: string) {
    this.consumers.delete(consumerId);
  }

  public addDataProducer(dataProducer: DataProducer) {
    this.dataProducers.set(dataProducer.id, dataProducer);
  }

  public getDataProducer(dataProducerId: string) {
    return this.dataProducers.get(dataProducerId);
  }

  public removeDataProducer(dataProducerId: string) {
    this.dataProducers.delete(dataProducerId);
  }

  public addDataConsumer(dataConsumer: DataConsumer) {
    this.dataConsumers.set(dataConsumer.id, dataConsumer);
  }

  public getDataConsumer(dataConsumerId: string) {
    return this.dataConsumers.get(dataConsumerId);
  }

  public removeDataConsumer(dataConsumerId: string) {
    this.dataConsumers.delete(dataConsumerId);
  }

  public serializeProducers() {
    return Array.from(this.producers.values()).map(p => ({
      producerId: p.id,
      kind: p.kind,
      peerId: this.id
    }));
  }

  public close() {
    this.transports.forEach(t => t.close());
    this.producers.forEach(p => p.close());
    this.consumers.forEach(c => c.close());
    this.dataProducers.forEach(dp => dp.close());
    this.dataConsumers.forEach(dc => dc.close());
    this.ws.close();
  }
}
