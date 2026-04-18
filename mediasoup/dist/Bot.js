export class Bot {
    directTransport;
    dataProducer;
    static async create(router) {
        const directTransport = await router.createDirectTransport({
            maxMessageSize: 512,
        });
        const dataProducer = await directTransport.produceData({
            label: 'bot',
            appData: { channel: 'bot' }
        });
        return new Bot(directTransport, dataProducer);
    }
    constructor(directTransport, dataProducer) {
        this.directTransport = directTransport;
        this.dataProducer = dataProducer;
    }
    get producerId() {
        return this.dataProducer.id;
    }
    async consumeData(dataProducer, peer) {
        const dataConsumer = await this.directTransport.consumeData({
            dataProducerId: dataProducer.id,
            appData: { channel: 'bot' }
        });
        dataConsumer.on('message', (message, ppid) => {
            // ppid 51 is WebRTC DataChannel string
            if (ppid !== 51)
                return;
            const text = message.toString('utf8');
            const response = `[Bot] ${peer.id} said: "${text}"`;
            this.dataProducer.send(response);
        });
    }
    close() {
        this.directTransport.close();
    }
}
//# sourceMappingURL=Bot.js.map