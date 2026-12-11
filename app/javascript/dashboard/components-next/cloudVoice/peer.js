// Meta takes a complete SDP in a single request. There is no trickle ICE endpoint.
function waitFor(peer, event, ready, timeout) {
  return new Promise((resolve, reject) => {
    let timer;
    let check;
    const finish = error => {
      clearTimeout(timer);
      peer.removeEventListener(event, check);
      if (error) reject(new Error('WebRTC negotiation failed'));
      else resolve();
    };
    check = () => {
      if (ready()) finish(false);
      else if (['failed', 'closed'].includes(peer.connectionState))
        finish(true);
    };
    timer = setTimeout(() => finish(!ready()), timeout);
    peer.addEventListener(event, check);
    check();
  });
}

export class AudioPeer {
  constructor(iceServers, onFailure, onBlocked) {
    this.iceServers = iceServers;
    this.onFailure = onFailure;
    this.onBlocked = onBlocked;
    this.speaker = new Audio();
    this.speaker.autoplay = true;
    this.speaker.onplaying = () => onBlocked(false);
  }

  createConnection() {
    const { iceServers, onBlocked, onFailure } = this;
    this.peer = new RTCPeerConnection({ iceServers });
    this.peer.ontrack = ({ track }) => {
      this.speaker.srcObject = new MediaStream([track]);
      this.speaker.play().catch(() => onBlocked(true));
    };
    this.peer.onconnectionstatechange = () => {
      clearTimeout(this.disconnectTimer);
      if (this.peer.connectionState === 'failed') onFailure();
      if (this.peer.connectionState === 'disconnected') {
        this.disconnectTimer = setTimeout(onFailure, 10000);
      }
    };
  }

  async start(offer) {
    const stream = await navigator.mediaDevices.getUserMedia({
      audio: { echoCancellation: true, noiseSuppression: true },
    });
    this.mic = stream.getAudioTracks()[0];
    if (this.closed) {
      this.mic.stop();
      throw new Error('Session closed');
    }
    // Chrome decides how to expose ICE addresses when the peer is created.
    // Wait for the microphone grant even on the first call in a fresh tab.
    this.createConnection();
    if (offer)
      await this.peer.setRemoteDescription({ type: 'offer', sdp: offer });
    this.peer.addTrack(this.mic, stream);
    const local = offer
      ? await this.peer.createAnswer()
      : await this.peer.createOffer();
    await this.peer.setLocalDescription(local);
    await waitFor(
      this.peer,
      'icegatheringstatechange',
      () => this.peer.iceGatheringState === 'complete',
      10000
    );
    return this.peer.localDescription.sdp;
  }

  async connect(answer) {
    if (answer)
      await this.peer.setRemoteDescription({ type: 'answer', sdp: answer });
    await waitFor(
      this.peer,
      'connectionstatechange',
      () => this.peer.connectionState === 'connected',
      20000
    );
  }

  close() {
    this.closed = true;
    clearTimeout(this.disconnectTimer);
    this.mic?.stop();
    this.speaker.pause();
    this.speaker.srcObject = null;
    if (!this.peer) return;
    this.peer.onconnectionstatechange = null;
    this.peer.ontrack = null;
    this.peer.close();
  }
}
