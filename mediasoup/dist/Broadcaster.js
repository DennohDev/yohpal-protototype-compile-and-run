export class Broadcaster {
    id;
    transports = new Map();
    producers = new Map();
    constructor(id) {
        this.id = id;
    }
    async createTransport(router) {
        const transport = await router.createPlainTransport({
            listenInfo: { protocol: 'udp', ip: '0.0.0.0' }, // Standard for PlainTransport
            rtcpMux: true,
            comedia: true
        });
        this.transports.set(transport.id, transport);
        return transport;
    }
    async produce(transportId, kind, rtpParameters) {
        const transport = this.transports.get(transportId);
        if (!transport)
            throw new Error('Transport not found');
        const producer = await transport.produce({ kind, rtpParameters });
        this.producers.set(producer.id, producer);
        return producer;
    }
    getProducer(producerId) {
        return this.producers.get(producerId);
    }
    close() {
        this.transports.forEach(t => t.close());
        this.producers.forEach(p => p.close());
    }
}
//# sourceMappingURL=Broadcaster.js.map