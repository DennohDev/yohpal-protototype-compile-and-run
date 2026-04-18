import type { Router, DataProducer } from 'mediasoup/types';
import { Peer } from './Peer.js';
export declare class Bot {
    private directTransport;
    private dataProducer;
    static create(router: Router): Promise<Bot>;
    private constructor();
    get producerId(): string;
    consumeData(dataProducer: DataProducer, peer: Peer): Promise<void>;
    close(): void;
}
