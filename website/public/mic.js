// Passes the microphone's sound on to the page, in pieces of about 40 ms.
registerProcessor('mic', class extends AudioWorkletProcessor {
  piece = new Float32Array(2048);
  n = 0;
  process([input]) {
    for (const x of input[0] ?? []) {
      this.piece[this.n++] = x;
      if (this.n === this.piece.length) {
        this.port.postMessage(this.piece);
        this.n = 0;
      }
    }
    return true;
  }
});
