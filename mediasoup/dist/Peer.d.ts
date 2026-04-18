import { WebSocket } from 'ws';
import * as mediasoup from 'mediasoup';
import type { WebRtcTransport, Producer, Consumer, DataProducer, DataConsumer } from 'mediasoup/types';
export interface PeerState {
    peerId: string;
    roomId: string | null;
    role: string | null;
}
export declare class Peer {
    id: string;
    ws: WebSocket;
    state: PeerState;
    private transports;
    private producers;
    private consumers;
    private dataProducers;
    private dataConsumers;
    constructor(peerId: string, ws: WebSocket);
    send(action: string, requestId: string | null, data: any): void;
    addTransport(transport: WebRtcTransport): void;
    getTransport(transportId: string): mediasoup.types.WebRtcTransport<mediasoup.types.AppData> | undefined;
    addProducer(producer: Producer): void;
    getProducer(producerId: string): mediasoup.types.Producer<mediasoup.types.AppData> | undefined;
    addConsumer(consumer: Consumer): void;
    getConsumer(consumerId: string): mediasoup.types.Consumer<mediasoup.types.AppData> | undefined;
    addDataProducer(dataProducer: DataProducer): void;
    getDataProducer(dataProducerId: string): mediasoup.types.DataProducer<mediasoup.types.AppData> | undefined;
    addDataConsumer(dataConsumer: DataConsumer): void;
    getDataConsumer(dataConsumerId: string): mediasoup.types.DataConsumer<mediasoup.types.AppData> | undefined;
    serializeProducers(): {
        producerId: string;
        kind: mediasoup.types.MediaKind;
        peerId: string;
    }[];
    close(): void;
}
