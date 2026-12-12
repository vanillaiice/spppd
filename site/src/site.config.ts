export default {
  title: 'SPPPD',
  description:
    'A free top-down racing game for Windows, macOS, Linux, Android and your browser. Slide for boost, race the AI or up to three friends online, and build your own tracks. Open source.',
  contact: 'vanillaiice1@proton.me',
  // The game's default online server, as the status page names it. The page asks
  // /api/status, which Caddy passes to the relay.
  relay: 'spppd.xyz',
  repo: 'https://github.com/vanillaiice/spppd',
  releases: 'https://github.com/vanillaiice/spppd/releases',
  github: 'https://github.com/vanillaiice/spppd',
  itch: 'https://vanillaiice.itch.io/spppd?ref=spppd.xyz',
  // The community server: feedback, ideas, finding a race. A never-expiring invite.
  discord: 'https://discord.gg/gPCvjny3qW',
  author: { name: 'vanillaiice', url: 'https://vanillaiice.xyz' },
  // The trailer on YouTube. When set, the hero links to it: a button after Play now,
  // and the clip itself. It's a plain link, so the page still loads nothing from
  // YouTube. Leave it empty to show no link.
  trailer: '',
  // The clip at the top of the home page, by name in public/media (name.mp4 and
  // name.jpg).
  heroClip: 'trailer-hero',
  // Self-hosted Umami (cookieless), deployed from ~/Projects/stats.hblabs.xyz. The ID is
  // public by design. It only counts visits on the real domain, never in dev or preview.
  // Leave websiteId empty to load no analytics at all.
  umami: {
    src: 'https://stats.hblabs.xyz/script.js',
    websiteId: '34e2efc4-618d-4d9d-a896-30e72f8b6d84',
    domains: 'spppd.xyz',
  },
};
