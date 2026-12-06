import downloads from '../downloads.json';

// The newest released version, which the game asks for at start (src/live.lua),
// to say on its main menu when there's a newer one. make site-downloads sets it.
export function GET() {
  return new Response(JSON.stringify({ version: downloads.version }) + '\n', {
    headers: { 'Content-Type': 'application/json' },
  });
}
