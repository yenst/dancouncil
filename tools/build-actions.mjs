// Council toolbar glyphs. Run from the repo root with node, librsvg and ImageMagick.
// A shared 24-unit grid leaves room for antialiasing at small UI scales.
import { execFileSync } from 'node:child_process'

const glyphs = {
    roulette: `
        <circle cx="12" cy="12" r="10"/>
        <circle cx="12" cy="12" r="6"/>
        <path d="M12 2v4m0 12v4M2 12h4m12 0h4M5 5l2.8 2.8m8.4 8.4L19 19M5 19l2.8-2.8m8.4-8.4L19 5"/>
        <path fill="white" stroke="none" d="M12 8.3 15 12l-3 3.7L9 12Z"/>`,
    poll: `
        <path d="M3 20.5h18"/>
        <path stroke-width="3.5" d="M5.5 15.5v-6M12 15.5v-12M18.5 15.5v-3"/>`,
    roll: `
        <rect x="3" y="3" width="18" height="18" rx="4"/>
        <g fill="white" stroke="none">
            <circle cx="7.5" cy="7.5" r="1.55"/><circle cx="16.5" cy="7.5" r="1.55"/>
            <circle cx="12" cy="12" r="1.55"/>
            <circle cx="7.5" cy="16.5" r="1.55"/><circle cx="16.5" cy="16.5" r="1.55"/>
        </g>`,
    disenchant: `
        <path d="m3 18 11-11 3 3-11 11H3Zm8-8 3 3"/>
        <path d="M6 3v5M3.5 5.5h5M19 14v6m-3-3h6M19.5 2v3M18 3.5h3"/>`,
    bank: `
        <path d="M2 8 12 2.5 22 8H2Zm3.5 3.5v6M12 11.5v6m6.5-6v6M2.5 21h19"/>`,
}

for (const [name, shapes] of Object.entries(glyphs)) {
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 24 24"
        fill="none" stroke="white" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
        ${shapes}</svg>`
    const input = execFileSync('rsvg-convert', [], { input: svg })
    execFileSync('magick', ['png:-', '-resize', '64x64', '-depth', '8', '-type', 'TrueColorAlpha',
        '-compress', 'none', 'Media/icons/' + name + '.tga'], { input })
}
