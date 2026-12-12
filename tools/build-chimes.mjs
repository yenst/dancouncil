// Original struck-glass tones. Run with node and ffmpeg from the repo root.
import { execFileSync } from 'node:child_process'

const rate = 44100
const tau = Math.PI * 2

function bell(time, frequency, decay) {
    if (time < 0) return 0
    const phase = tau * frequency * time
    const attack = 1 - Math.exp(-time * 450)
    const fundamental = Math.sin(phase) + 0.32 * Math.sin(phase * 1.004)
    const overtones = 0.34 * Math.sin(phase * 2.01) + 0.13 * Math.sin(phase * 3.92)
    return attack * Math.exp(-time * decay) * (fundamental + overtones * Math.exp(-time * 10))
}

function save(name, seconds, sample) {
    const audio = Buffer.alloc(Math.ceil(rate * seconds) * 2)
    for (let i=0; i<audio.length/2; i++) {
        const t = i/rate
        const fade = Math.min(1, (seconds-t)*15)
        audio.writeInt16LE(Math.round(32767 * Math.tanh(sample(t)) * fade), i*2)
    }
    execFileSync('ffmpeg', ['-y','-v','error','-f','s16le','-ar',String(rate),'-ac','1','-i','-',
        '-c:a','libvorbis','-q:a','5','Media/roulette/'+name+'.ogg'], {input:audio})
}

// Each divider strike climbs toward the final suspended fourth.
const climb = [392, 493.88, 587.33, 783.99, 1046.5]
climb.forEach((f,i)=>save('note'+(i+1),.43,t=>.135*bell(t,f,8)+.065*bell(t,f/2,12)))
const chord = [196,392,493.88,587.33,783.99,987.77,1174.66,1567.98]
save('win',1.85,t=>chord.reduce((sum,f,i)=>sum+.115*bell(t-i*.047,f,2.7),0)
    + .21 * Math.sin(tau*(98*t + 1.6*(1-Math.exp(-t*26)))) * Math.exp(-t*10))
