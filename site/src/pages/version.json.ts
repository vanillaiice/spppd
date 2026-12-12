import downloads from '../downloads.json';
import { codename } from '../lib/repo';

// The newest released version, which the game asks for at start (src/live.lua),
// to say on its main menu when there's a newer one. make site-downloads sets it.
export function GET() {
  const name = codename(downloads.version);
  const body = name ? { version: downloads.version, codename: name } : { version: downloads.version };
  return new Response(JSON.stringify(body) + '\n', {
    headers: { 'Content-Type': 'application/json' },
  });
}
