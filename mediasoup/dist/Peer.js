import { WebSocket } from 'ws';
export class Peer {
    id;
    ws;
    state;
    transports = new Map();
    producers = new Map();
    consumers = new Map();
    dataProducers = new Map();
    dataConsumers = new Map();
    constructor(peerId, ws) {
        this.id = peerId;
        this.ws = ws;
        this.state = {
            peerId,
            roomId: null,
            role: null
        };
    }
    send(action, requestId, data) {
        if (this.ws.readyState === WebSocket.OPEN) {
            this.ws.send(JSON.stringify({ action, requestId, data }));
        }
    }
    addTransport(transport) {
        this.transports.set(transport.id, transport);
    }
    getTransport(transportId) {
        return this.transports.get(transportId);
    }
    addProducer(producer) {
        this.producers.set(producer.id, producer);
    }
    getProducer(producerId) {
        return this.producers.get(producerId);
    }
    addConsumer(consumer) {
        this.consumers.set(consumer.id, consumer);
    }
    getConsumer(consumerId) {
        return this.consumers.get(consumerId);
    }
    addDataProducer(dataProducer) {
        this.dataProducers.set(dataProducer.id, dataProducer);
    }
    getDataProducer(dataProducerId) {
        return this.dataProducers.get(dataProducerId);
    }
    addDataConsumer(dataConsumer) {
        this.dataConsumers.set(dataConsumer.id, dataConsumer);
    }
    getDataConsumer(dataConsumerId) {
        return this.dataConsumers.get(dataConsumerId);
    }
    serializeProducers() {
        return Array.from(this.producers.values()).map(p => ({
            producerId: p.id,
            kind: p.kind,
            peerId: this.id
        }));
    }
    close() {
        this.transports.forEach(t => t.close());
        this.producers.forEach(p => p.close());
        this.consumers.forEach(c => c.close());
        this.dataProducers.forEach(dp => dp.close());
        this.dataConsumers.forEach(dc => dc.close());
        this.ws.close();
    }
}
//# sourceMappingURL=Peer.js.map