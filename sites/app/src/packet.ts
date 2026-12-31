// A message or a reply as one run of bytes, as `Packet(framed:)` in Packages/PoopalzPages has it.
export interface Packet {
  json: string;
  bytes: Uint8Array[];
}

export function framed({ json, bytes }: Packet): Uint8Array {
  const parts = [new TextEncoder().encode(json), ...bytes];
  const all = new Uint8Array(parts.reduce((length, part) => length + 4 + part.length, 0));
  const view = new DataView(all.buffer);
  let at = 0;
  for (const part of parts) {
    view.setUint32(at, part.length, true);
    all.set(part, at + 4);
    at += 4 + part.length;
  }
  return all;
}

/** Copies each part out, because the brain's memory moves and is written over. */
export function unframed(all: Uint8Array): Packet {
  const view = new DataView(all.buffer, all.byteOffset, all.byteLength);
  const parts: Uint8Array[] = [];
  for (let at = 0; at < all.length;) {
    const end = at + 4 + view.getUint32(at, true);
    parts.push(all.slice(at + 4, end));
    at = end;
  }
  const [json, ...bytes] = parts;
  return { json: new TextDecoder().decode(json), bytes };
}
