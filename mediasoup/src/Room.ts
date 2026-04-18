import type { 
  Router, 
  WebRtcServer, 
  AudioLevelObserver, 
  ActiveSpeakerObserver,
  Producer
} from 'mediasoup/types';
import { Peer } from './Peer.js';
import { Bot } from './Bot.js';
import { Broadcaster } from './Broadcaster.js';

export class Room {
  public id: string;
  public router: Router;
  public webRtcServer: WebRtcServer;
  public peers: Map<string, Peer> = new Map();
  public broadcasters: Map<string, Broadcaster> = new Map();
  public bot?: Bot;
  
  private audioLevelObserver: AudioLevelObserver;
  private activeSpeakerObserver: ActiveSpeakerObserver;
  
  public static async create(roomId: string, router: Router, webRtcServer: WebRtcServer): Promise<Room> {
    const audioLevelObserver = await router.createAudioLevelObserver({
      maxEntries: 10,
      threshold: -80,
      interval: 800
    });

    const activeSpeakerObserver = await router.createActiveSpeakerObserver();

    const room = new Room(roomId, router, webRtcServer, audioLevelObserver, activeSpeakerObserver);
    
    room.handleObservers();

    // Optionally create a bot for every room (like the demo)
    room.bot = await Bot.create(router);

    return room;
  }

  private constructor(
    roomId: string, 
    router: Router, 
    webRtcServer: WebRtcServer,
    audioLevelObserver: AudioLevelObserver,
    activeSpeakerObserver: ActiveSpeakerObserver
  ) {
    this.id = roomId;
    this.router = router;
    this.webRtcServer = webRtcServer;
    this.audioLevelObserver = audioLevelObserver;
    this.activeSpeakerObserver = activeSpeakerObserver;
  }

  private handleObservers() {
    this.activeSpeakerObserver.on('dominantspeaker', ({ producer }: { producer: Producer }) => {
      console.log(`[active speaker changed] peerId:${producer.appData.peerId}`);
      this.broadcast('activeSpeaker', { 
        peerId: producer.appData.peerId,
        producerId: producer.id
      });
    });

    this.audioLevelObserver.on('volumes', (volumes: { producer: Producer; volume: number }[]) => {
      const levels = volumes.map(({ producer, volume }) => ({
        peerId: producer.appData.peerId,
        volume
      }));
      if (levels.length > 0) {
        this.broadcast('audioLevels', { levels });
      }
    });

    this.audioLevelObserver.on('silence', () => {
      this.broadcast('activeSpeaker', { peerId: null });
    });
  }

  public addPeer(peer: Peer) {
    this.peers.set(peer.id, peer);
    peer.state.roomId = this.id;
  }

  public removePeer(peerId: string) {
    this.peers.delete(peerId);
  }

  public getPeer(peerId: string) {
    return this.peers.get(peerId);
  }

  public async addProducerToObservers(producer: Producer) {
    if (producer.kind === 'audio') {
      await this.audioLevelObserver.addProducer({ producerId: producer.id });
      await this.activeSpeakerObserver.addProducer({ producerId: producer.id });
    }
  }

  public broadcast(action: string, data: any, exceptPeerId?: string) {
    this.peers.forEach(peer => {
      if (peer.id === exceptPeerId) return;
      peer.send(action, null, data);
    });
  }

  public async getOrCreateBroadcaster(broadcasterId: string): Promise<Broadcaster> {
    if (this.broadcasters.has(broadcasterId)) return this.broadcasters.get(broadcasterId)!;
    const broadcaster = new Broadcaster(broadcasterId);
    this.broadcasters.set(broadcasterId, broadcaster);
    return broadcaster;
  }

  public close() {
    this.router.close();
    this.audioLevelObserver.close();
    this.activeSpeakerObserver.close();
    if (this.bot) this.bot.close();
    this.broadcasters.forEach(b => b.close());
    this.peers.forEach(peer => peer.close());
    this.peers.clear();
  }
}
