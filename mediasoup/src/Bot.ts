import type { 
  Router, 
  DirectTransport, 
  DataProducer, 
  DataConsumer 
} from 'mediasoup/types';
import { Peer } from './Peer.js';

export class Bot {
  private directTransport: DirectTransport;
  private dataProducer: DataProducer;

  public static async create(router: Router): Promise<Bot> {
    const directTransport = await router.createDirectTransport({
      maxMessageSize: 512,
    });

    const dataProducer = await directTransport.produceData({
      label: 'bot',
      appData: { channel: 'bot' }
    });

    return new Bot(directTransport, dataProducer);
  }

  private constructor(directTransport: DirectTransport, dataProducer: DataProducer) {
    this.directTransport = directTransport;
    this.dataProducer = dataProducer;
  }

  public get producerId(): string {
    return this.dataProducer.id;
  }

  public async consumeData(dataProducer: DataProducer, peer: Peer) {
    const dataConsumer = await this.directTransport.consumeData({
      dataProducerId: dataProducer.id,
      appData: { channel: 'bot' }
    });

    dataConsumer.on('message', (message: Buffer, ppid: number) => {
      // ppid 51 is WebRTC DataChannel string
      if (ppid !== 51) return;

      const text = message.toString('utf8');
      const response = `[Bot] ${peer.id} said: "${text}"`;
      
      this.dataProducer.send(response);
    });
  }

  public close() {
    this.directTransport.close();
  }
}
