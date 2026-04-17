export class Room {
    id;
    router;
    webRtcServer;
    peers = new Map();
    audioLevelObserver;
    activeSpeakerObserver;
    static async create(roomId, router, webRtcServer) {
        const audioLevelObserver = await router.createAudioLevelObserver({
            maxEntries: 10,
            threshold: -80,
            interval: 800
        });
        const activeSpeakerObserver = await router.createActiveSpeakerObserver();
        const room = new Room(roomId, router, webRtcServer, audioLevelObserver, activeSpeakerObserver);
        room.handleObservers();
        return room;
    }
    constructor(roomId, router, webRtcServer, audioLevelObserver, activeSpeakerObserver) {
        this.id = roomId;
        this.router = router;
        this.webRtcServer = webRtcServer;
        this.audioLevelObserver = audioLevelObserver;
        this.activeSpeakerObserver = activeSpeakerObserver;
    }
    handleObservers() {
        this.activeSpeakerObserver.on('dominantspeaker', ({ producer }) => {
            console.log(`[active speaker changed] peerId:${producer.appData.peerId}`);
            this.broadcast('activeSpeaker', {
                peerId: producer.appData.peerId,
                producerId: producer.id
            });
        });
        this.audioLevelObserver.on('volumes', (volumes) => {
            // Potentially useful for UI volume indicators
            const levels = volumes.map(({ producer, volume }) => ({
                peerId: producer.appData.peerId,
                volume
            }));
            // Only broadcast if there are levels to save bandwidth
            if (levels.length > 0) {
                this.broadcast('audioLevels', { levels });
            }
        });
        this.audioLevelObserver.on('silence', () => {
            this.broadcast('activeSpeaker', { peerId: null });
        });
    }
    addPeer(peer) {
        this.peers.set(peer.id, peer);
        peer.state.roomId = this.id;
    }
    removePeer(peerId) {
        this.peers.delete(peerId);
    }
    getPeer(peerId) {
        return this.peers.get(peerId);
    }
    async addProducerToObservers(producer) {
        if (producer.kind === 'audio') {
            await this.audioLevelObserver.addProducer({ producerId: producer.id });
            await this.activeSpeakerObserver.addProducer({ producerId: producer.id });
        }
    }
    broadcast(action, data, exceptPeerId) {
        this.peers.forEach(peer => {
            if (peer.id === exceptPeerId)
                return;
            peer.send(action, null, data);
        });
    }
    close() {
        this.router.close();
        this.audioLevelObserver.close();
        this.activeSpeakerObserver.close();
        this.peers.forEach(peer => peer.close());
        this.peers.clear();
    }
}
//# sourceMappingURL=Room.js.map