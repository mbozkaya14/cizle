// Yumuşak, kısa sesler (WebAudio). Ses düzeyi en fazla 0.15; tercih kapalıysa sessiz.
import { prefs } from './prefs.js';

let ctx = null;

/** @param {number[]} freqs @param {number} dur */
function play(freqs, dur = 0.12, volume = 0.12) {
  if (!prefs.sound) return;
  try {
    ctx ??= new AudioContext();
    let t = ctx.currentTime;
    for (const f of freqs) {
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.value = f;
      gain.gain.setValueAtTime(0, t);
      gain.gain.linearRampToValueAtTime(Math.min(volume, 0.15), t + 0.02);
      gain.gain.exponentialRampToValueAtTime(0.0001, t + dur);
      osc.connect(gain).connect(ctx.destination);
      osc.start(t);
      osc.stop(t + dur + 0.02);
      t += dur * 0.8;
    }
  } catch { /* ses yoksa sessiz geç */ }
}

export const sound = {
  solved: () => play([523, 659, 784], 0.14),
  turnStart: () => play([440, 554], 0.12, 0.08),
  tick: () => play([660], 0.06, 0.05),
};
