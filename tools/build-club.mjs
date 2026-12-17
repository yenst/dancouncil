// Orthographic mirror ball atlas and independently lit scenery for Casino Royale.
// Run from the repo root with node, librsvg and ImageMagick.
import { writeFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
const repeat = (n, f) => Array.from({length:n}, (_,i)=>f(i)).join('')
function asset(name,w,h,body) {
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}">${body}</svg>`
    if (process.argv[2]) return writeFileSync(process.argv[2]+'/'+name+'.svg',svg)
    const input=execFileSync('rsvg-convert',[],{input:svg,maxBuffer:8e6})
    execFileSync('magick',['png:-','-depth','8','-type','TrueColorAlpha','-compress','none','Media/roulette/'+name+'.tga'],{input})
}

const {sin,cos,PI,round,max,min}=Math
const shade=(x,y,z,t)=>{
    const spot=(a,b,c)=>max(0,a*x+b*y+c*z)**18
    const key=spot(-.52,-.58,.63), rim=spot(.82,.18,.55), fill=spot(-.38,.73,.57)
    const glint=(.5+.5*cos(t*5+x*97+y*63))**16
    const base=22+55*z+glint*98+30*sin(x*9+y*14)
    const white=key*260+rim*104+fill*156
    return 'rgb('+[base+white+rim*114,base+white+fill*75,base*1.35+white+key*90+rim*100].map(v=>round(min(255,max(0,v)))).join(',')+')'
}
// The longitude shifts a tile pitch across 16 frames. Fixed lights reflect
// differently in the moving facets while the silhouette stays circular.
asset('mirror',512,512,repeat(16,k=>{
    const point=(a,b)=>[62*sin(a)*cos(b),62*sin(b)].map(v=>v.toFixed(2)).join(',')
    const tile=PI/14
    return `<g transform="translate(${64+k%4*128} ${64+Math.floor(k/4)*128})"><circle r="62" fill="#141333"/>`+
        repeat(14,j=>repeat(15,i=>{
            const a=(i-8+k/16)*tile,b=(j-7)*tile
            const l=max(-PI/2,a),r=min(PI/2,a+tile)
            if(r<=l)return ''
            const c=shade(sin(a+tile/2)*cos(b+tile/2),sin(b+tile/2),cos(a+tile/2)*cos(b+tile/2),k*PI/8)
            return `<polygon points="${point(l,b)} ${point(r,b)} ${point(r,b+tile)} ${point(l,b+tile)}" stroke="#18162e" stroke-width="1.1" fill="${c}"/>`
        }))+'<circle r="62" stroke="#d4d7ff" stroke-width="1" fill="none"/></g>'
}))
asset('spot',256,256,`<defs><linearGradient id="cone" x2="0" y2="1">
<stop stop-color="white"/><stop offset="1" stop-color="white" stop-opacity="0"/></linearGradient></defs>`+
repeat(14,i=>`<path d="M126 4h4L${196+i*4} 252H${60-i*4}Z" opacity=".056" fill="url(#cone)"/>`))
// Transparent scalloped light falloff around a stepped proscenium.
asset('alcove',256,512,`<defs>
<radialGradient id="room" r=".59"><stop stop-color="#422257"/><stop offset=".64" stop-color="#17122f"/>
<stop offset=".84" stop-color="#09081c" stop-opacity=".91"/><stop offset="1" stop-color="#0b071c" stop-opacity="0"/></radialGradient>
<linearGradient id="trim" x2="0" y2="1"><stop stop-color="#725436"/><stop offset=".32" stop-color="#ffe2a4"/>
<stop offset="1" stop-color="#815d46" stop-opacity="0"/></linearGradient></defs>
<rect width="256" height="512" fill="url(#room)"/>`+
repeat(5,i=>`<path d="M${24+6*i} 440V${135+6*i}l48 -58h${112-12*i}l48 58V440" stroke="url(#trim)" stroke-width="${i===0?2:1}" opacity="${.86-i*.115}" fill="none"/>`))
asset('floor',512,256,repeat(4,frame=>`<g transform="translate(${frame%2*256} ${Math.floor(frame/2)*128})">`+repeat(6,row=>repeat(11,col=>{
    const p=(x,y)=>[128+(x-5.5)*(15+4*y),y*8+y*y*2].join(',')
    return `<polygon points="${p(col,row)} ${p(col+1,row)} ${p(col+1,row+1)} ${p(col,row+1)}" fill="white" opacity="${(1-row/6)*(.25+.7*(.5+.5*sin(col*41+row*23+frame*PI/2)))*max(0,1-Math.abs(col-5)*.19)}" stroke="black" stroke-width="2"/>`
}))+'</g>'))
