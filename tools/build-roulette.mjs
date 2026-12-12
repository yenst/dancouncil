// Build the concentric sprite layers used by RouletteWindow.lua in 320-unit space.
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
const gold = ['#ffc455','#f59c25','#c26a14','#ffdd75','#fff3ad','#e99522']
const wine = ['#710c24','#480c20','#9f1429','#640924','#460d21','#8d1528']
function bevel(r,inner,n,colors) {
    return repeat(n,(i,d)=>{
        const a = i*d, b = a+d
        const p = point(r,a), q = point(r,b), u = point(inner,a), v = point(inner,b)
        return polygon([p,q,u],colors[i%6])+polygon([q,v,u],colors[(i+2)%6])
    })
}
sprite('track',320,512,
    circle(158,'#70310e')+bevel(157,146,48,gold)+circle(146,'#ffe792')+
    circle(144,'#351521')+circle(141,'#58242a')+circle(134,'#451d25')+
    circle(128,'#1b111c')+circle(124,'#ffb83c')+circle(122,'#6f321c')+
    circle(120,'#e39831')+circle(119,'#231521')+
    repeat(8,(i,d)=>polygon([point(128,i*d),point(132,i*d+.025),point(140,i*d),point(132,i*d-.025)],'#f7cd73')))
sprite('hub',144,256,
    circle(71,'#622409')+bevel(70,63,32,gold)+circle(63,'#fed678')+
    circle(61,'#420c20')+bevel(59,21,24,wine)+circle(22,'#44121d')+
    repeat(8,(i,d)=>{
        const a=i*d, tip=point(i%2?34:55,a)
        return polygon([[0,0],point(15,a-d/2),tip],'#fff0a0')+
            polygon([[0,0],point(15,a+d/2),tip],'#e38913')
    })+circle(11,'#762d0d')+bevel(10,4,8,gold)+circle(4,'#ffec93'))
// Each pocket is centred 94 units from the spindle. Shared edges overlap
// slightly to keep the brass separators continuous at fractional UI scales.
for (let n=20;n<=40;n++) {
    const a=Math.PI/n
    const p=(r,t)=>[r*Math.sin(t),94-r*Math.cos(t)]
    const sector=(r,s,t,u,c)=>polygon([p(r,t),p(r,u),p(s,u),p(s,t)],c)
    sprite('p'+n,64,128,
        sector(69,120,-a-.004,a+.004,'#ffffff')+
        sector(69,113,-a,a,'#cecece')+
        polygon([p(90,-a),p(113,a),p(90,a)],'#e5e5e5')+
        sector(69,89,-a,a,'#959595'))
}
sprite('divider',64,128,polygon([[-.6,25],[-1,-26],[1,-26],[.6,25]],'#edb44c'))
sprite('ball',20,64,
    circle(9,'#895130')+circle(8.5,'#deb67e')+
    '<g transform="translate(-1 -1)">'+circle(7.5,'#fff2c6')+
    '<g transform="translate(-1 -1)">'+circle(5.5,'#fffdf3')+'</g></g>')
sprite('shadow',24,64,'<circle r="10" fill="#100817" opacity=".55"/>')

// Additive light maps. Keep the centre clear so the loot icon remains readable.
sprite('halo',100,64, `<defs><radialGradient id="light">
    <stop stop-color="white"/><stop offset=".26" stop-color="white" stop-opacity=".64"/>
    <stop offset=".6" stop-color="white" stop-opacity=".18"/>
    <stop offset="1" stop-color="white" stop-opacity="0"/>
    </radialGradient></defs>` + circle(50,'url(#light)'))
sprite('glint',100,64,polygon([[0,-50],[7,-9],[40,0],[7,9],[0,50],[-7,9],[-40,0],[-7,-9]],'white'))
sprite('rays',200,256,repeat(24,(i,d)=>{
    const a=i*d, r=98-(i*19)%39
    return polygon([point(14,a-.15),point(r,a),point(14,a+.15)],'white')
}))
sprite('wave',100,256,'<circle r="48" stroke="white" stroke-width="1.2" fill="none"/>')
// Dark edging keeps the personal pointer legible against either brass or felt.
sprite('pointer',24,64,'<path d="M2 -8 0 -7 -2 -8 -10 -10 -10 -3 0 10 10 -3 10 -10Z" fill="#5cfff1" stroke="#05272a" stroke-width="2" stroke-linejoin="round"/>')
