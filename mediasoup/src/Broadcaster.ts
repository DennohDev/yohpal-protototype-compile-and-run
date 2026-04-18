import type { 
  Router, 
  PlainTransport, 
  Producer, 
  RtpParameters 
} from 'mediasoup/types';

export class Broadcaster {
  public id: string;
  private transports: Map<string, PlainTransport> = new Map();
  private producers: Map<string, Producer> = new Map();

  constructor(id: string) {
    this.id = id;
  }

  public async createTransport(router: Router): Promise<PlainTransport> {
    const transport = await router.createPlainTransport({
      listenInfo: { protocol: 'udp', ip: '0.0.0.0' }, // Standard for PlainTransport
      rtcpMux: true,
      comedia: true
    });

    this.transports.set(transport.id, transport);
    return transport;
  }

  public async produce(transportId: string, kind: 'audio' | 'video', rtpParameters: RtpParameters): Promise<Producer> {
    const transport = this.transports.get(transportId);
    if (!transport) throw new Error('Transport not found');

    const producer = await transport.produce({ kind, rtpParameters });
    this.producers.set(producer.id, producer);
    return producer;
  }

  public getProducer(producerId: string) {
    return this.producers.get(producerId);
  }

  public close() {
    this.transports.forEach(t => t.close());
    this.producers.forEach(p => p.close());
  }
}
