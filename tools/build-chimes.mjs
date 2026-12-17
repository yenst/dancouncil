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

// Palm strike on felt over a resonant wooden cabinet. Seeded noise for the attack.
let seed = 41
save('slam', .43, t => {
    seed = (1664525 * seed + 1013904223) >>> 0
    const slap = (seed / 2147483648 - 1) * Math.exp(-t * 160)
    const body = Math.sin(tau * (83 * t + .75 * (1 - Math.exp(-t * 70))))
    const wood = Math.sin(tau * 178 * t) + .4 * Math.sin(tau * 311 * t)
    return (1 - Math.exp(-t * 1300)) * (.3 * slap + .54 * body * Math.exp(-t * 15)
        + .18 * wood * Math.exp(-t * 27))
})

// User391915396, Hitmarker Sound Effect (CC0), https://freesound.org/s/570335/
execFileSync('ffmpeg', ['-v','error','-y','-i','assets/hitmarker.mp3','-af','atrim=end=0.15',
    '-ar','44100','-ac','1','-c:a','libvorbis','-q:a','7','Media/roulette/hitmarker.ogg'])

// Brief two-reed air horn for a group slam.
save('airhorn', .48, t => {
    const reed = f => {
        const phase = tau * f * (t + .0021 * Math.exp(-55 * t) - .023 * t * t)
        return Math.tanh(2.4 * Math.sin(phase)) + .3 * Math.sin(2 * phase)
    }
    const envelope = (1 - Math.exp(-t * 95)) * Math.exp(-Math.max(0, t - .22) * 17)
    return .14 * envelope * (reed(349.23) + reed(440))
})
