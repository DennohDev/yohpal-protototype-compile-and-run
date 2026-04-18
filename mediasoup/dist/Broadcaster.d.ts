import type { Router, PlainTransport, Producer, RtpParameters } from 'mediasoup/types';
export declare class Broadcaster {
    id: string;
    private transports;
    private producers;
    constructor(id: string);
    createTransport(router: Router): Promise<PlainTransport>;
    produce(transportId: string, kind: 'audio' | 'video', rtpParameters: RtpParameters): Promise<Producer>;
    getProducer(producerId: string): Producer<import("mediasoup/types").AppData> | undefined;
    close(): void;
}
