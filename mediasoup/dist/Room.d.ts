import type { Router, WebRtcServer, Producer } from 'mediasoup/types';
import { Peer } from './Peer.js';
import { Bot } from './Bot.js';
import { Broadcaster } from './Broadcaster.js';
export declare class Room {
    id: string;
    router: Router;
    webRtcServer: WebRtcServer;
    peers: Map<string, Peer>;
    broadcasters: Map<string, Broadcaster>;
    bot?: Bot;
    private audioLevelObserver;
    private activeSpeakerObserver;
    static create(roomId: string, router: Router, webRtcServer: WebRtcServer): Promise<Room>;
    private constructor();
    private handleObservers;
    addPeer(peer: Peer): void;
    removePeer(peerId: string): void;
    getPeer(peerId: string): Peer | undefined;
    addProducerToObservers(producer: Producer): Promise<void>;
    broadcast(action: string, data: any, exceptPeerId?: string): void;
    getOrCreateBroadcaster(broadcasterId: string): Promise<Broadcaster>;
    close(): void;
}
