// Build the table, hub and shared light maps. The 3D wheel layers are separate
// art masters in Media/roulette (track, pockets, divider, ball, gloss and pointer).
// Run from the repo root with node, librsvg and ImageMagick.
import { execFileSync } from 'node:child_process'
import { mkdirSync } from 'node:fs'

const output = 'Media/roulette'
mkdirSync(output, { recursive: true })
const sprite = (name, width, size, content) => {
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${size * 2}" height="${size * 2}" viewBox="${-width / 2} ${-width / 2} ${width} ${width}">${content}</svg>`
    const input = execFileSync('rsvg-convert', [], { input: svg, maxBuffer: 8e6 })
    execFileSync('magick', ['png:-', '-resize', size+'x'+size, '-depth','8','-type','TrueColorAlpha','-compress','none', output+'/'+name+'.tga'], { input })
}
const point = (r,a) => [r*Math.sin(a), -r*Math.cos(a)]
const circle = (r,c) => `<circle r="${r}" fill="${c}"/>`
const polygon = (points,c) => `<polygon points="${points.join(' ')}" fill="${c}"/>`
const repeat = (n,fn) => Array.from({length:n}, (_,i)=>fn(i,2*Math.PI/n)).join('')
// Fixed table, lit from above. Leave the annulus from 163 to 229 clear for names.
const rings = (r,color,width,alpha) =>
    `<circle r="${r}" fill="none" stroke="${color}" stroke-width="${width}" opacity="${alpha}"/>`
const brass = 'url(#brass)'
const metal = `<linearGradient id="brass" x2="90%" y2="65%">
    <stop stop-color="#795433"/><stop offset=".18" stop-color="#ffebb2"/>
    <stop offset=".37" stop-color="#ab7745"/><stop offset=".53" stop-color="#f8d696"/>
    <stop offset=".76" stop-color="#76512d"/><stop offset=".92" stop-color="#ffe2a2"/>
    <stop offset="1" stop-color="#986b3e"/></linearGradient>`
sprite('baize',478,512,`<defs>${metal}
    <radialGradient id="velvet">
    <stop offset=".42" stop-color="#144537"/><stop offset=".67" stop-color="#0e322a"/>
    <stop offset=".8" stop-color="#0b2622"/><stop offset="1" stop-color="#061915"/>
    </radialGradient>
    <pattern id="weave" width="4" height="4" patternUnits="userSpaceOnUse">
        <path d="M0 1l1 -1M1 4l3 -3" stroke="#adf0cc" stroke-width=".6" opacity=".07"/>
    </pattern></defs>
    <rect x="-239" y="-239" width="478" height="478" fill="url(#velvet)"/>
    <rect x="-239" y="-239" width="478" height="478" fill="url(#weave)"/>`+
    rings(234,brass,1,.65)+rings(230,brass,.6,.6)+rings(163,brass,.7,.5)+
    repeat(120,(i,d)=>`<path d="M${point(230,i*d)}L${point(i%5?232:234,i*d)}" stroke="#e1bd79" stroke-width=".9" opacity=".55"/>`)+
    repeat(4,i=>`<g transform="rotate(${i*90})" stroke="#d7b479" opacity=".65" fill="none">
        <path d="M-228 -106V-206L-206 -228H-106M-223 -131V-190L-190 -223H-131" stroke-width=".85"/>
        <path d="M-223 -223v12l12 -12Z M-205 -205l13 7 11 17 -17 -11Z" fill="#d7b479"/>
        <path d="M-218 -178L-198 -158M-178 -218L-158 -198" stroke-width=".7"/></g>`))

// Uniform TGA dimensions preserve the hub's centre of rotation in WoW.
execFileSync('magick', ['assets/roulette-hub.png','-resize','512x512','-depth','8',
    '-type','TrueColorAlpha','-compress','none',output+'/hub.tga'])
sprite('chip',24,64,`<defs>${metal}</defs>`+circle(11.6,'#071311')+
    rings(10.4,brass,2,.8)+rings(8.5,brass,.55,.72)+
    repeat(8,(i,d)=>polygon([point(9.2,i*d-.12),point(11.5,i*d-.12),
        point(11.5,i*d+.12),point(9.2,i*d+.12)],'#243932')))

// Additive light maps. Keep the centre clear so the loot icon remains readable.
sprite('halo',100,64, `<defs><radialGradient id="light">
    <stop stop-color="white"/><stop offset=".26" stop-color="white" stop-opacity=".64"/>
    <stop offset=".6" stop-color="white" stop-opacity=".18"/>
    <stop offset="1" stop-color="white" stop-opacity="0"/>
    </radialGradient></defs>` + circle(50,'url(#light)'))
sprite('glint',100,64,polygon([[0,-50],[7,-9],[40,0],[7,9],[0,50],[-7,9],[-40,0],[-7,-9]],'white'))
sprite('wave',100,256,'<circle r="48" stroke="white" stroke-width="1.2" fill="none"/>')

// Pad each pose to a square so WoW can rotate around the cuff without stretching.
for (let i = 0; i < 3; i++) {
    execFileSync('magick', ['assets/roulette-hands.png', '-crop', `512x1024+${512*i}+0`,
        '+repage', '-background', 'none', '-gravity', 'center', '-extent', '1024x1024',
        '-resize', '256x256', '-depth', '8', '-type', 'TrueColorAlpha', '-compress',
        'none', output + '/hand' + i + '.tga'])
}

// Open centre keeps the palm visible through the hit flash.
sprite('hitmarker', 48, 128,
    '<path d="M-17 -17L-6 -6M6 -6L17 -17M-17 17L-6 6M6 6L17 17" stroke="#181109" stroke-width="5"/>' +
    '<path d="M-17 -17L-6 -6M6 -6L17 -17M-17 17L-6 6M6 6L17 17" stroke="white" stroke-width="3"/>')
