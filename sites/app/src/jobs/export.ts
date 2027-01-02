import type { PageJob } from "../brain";

// Makes the files the Export page asks for, and shares or downloads them. What it can ask, and what comes back, is at the top of
// Export.swift.

interface Line { text: string; x: number; y: number; size: number; bold: boolean; color: string; width: number }

type Export =
  | { do: "times"; at: number[] }
  | { do: "csv"; name: string; text: string }
  | { do: "pdf"; name: string; width: number; height: number; pages: Line[][] }
  | { do: "forget" };

export const exportJob: PageJob = async (input: Export) => ({ result: await answer(input) });

async function answer(input: Export): Promise<{ value: unknown } | { error: "cancelled" | "refused" | "unsupported" }> {
  try {
    if (input.do === "times") return { value: times(input.at) };
    if (input.do === "csv") return await share(new File([input.text], input.name, { type: "text/csv" }));
    if (input.do === "pdf") return await share(new File([pdf(input.pages, input.width, input.height)], input.name, { type: "application/pdf" }));
    // The browser has the file by now, and nothing is kept here.
    if (input.do === "forget") return { value: null };
    return { error: "unsupported" };
  } catch {
    return { error: "refused" };
  }
}

function times(at: number[]) {
  const words = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short" });
  return { minutes: at.map((ms) => -new Date(ms).getTimezoneOffset()), words: at.map((ms) => words.format(ms)) };
}

async function share(file: File): Promise<{ value: null } | { error: "cancelled" }> {
  // On a phone that's its share sheet. A computer's people look for it in their downloads.
  if (matchMedia("(pointer: coarse)").matches && navigator.canShare?.({ files: [file] })) {
    try {
      await navigator.share({ files: [file] });
      return { value: null };
    } catch (error) {
      if (error instanceof DOMException && error.name === "AbortError") return { error: "cancelled" };
    }
  }
  const link = document.createElement("a");
  link.href = URL.createObjectURL(file);
  link.download = file.name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
  return { value: null };
}

/** The letters a PDF's own Helvetica has, and their numbers there. */
const letters = new Map(
  [...new TextDecoder("windows-1252").decode(Uint8Array.from({ length: 256 }, (_, i) => i))]
    .map((letter, i) => [letter, i] as const)
    .filter(([letter, i]) => i >= 32 && (i < 127 || i > 159 || letter.codePointAt(0) !== i)),
);

export function pdf(pages: Line[][], width: number, height: number): Uint8Array<ArrayBuffer> {
  const canvas = document.createElement("canvas");
  const pen = canvas.getContext("2d")!;
  const utf8 = new TextEncoder();
  const objects: Uint8Array[][] = [];
  const add = (...parts: (string | Uint8Array)[]) => objects.push(parts.map((part) => (typeof part === "string" ? utf8.encode(part) : part)));
  const stream = (about: string, body: Uint8Array) => add(`<< ${about} /Length ${body.length} >>\nstream\n`, body, "\nendstream");
  const font = (name: string) => add(`<< /Type /Font /Subtype /Type1 /BaseFont /${name} /Encoding /WinAnsiEncoding >>`);

  add("<< /Type /Catalog /Pages 2 0 R >>");
  add(); // The list of pages, once they're all there.
  font("Helvetica");
  font("Helvetica-Bold");

  /** Words with a letter Helvetica doesn't have, such as an emoji, as a picture of them. */
  const picture = ({ text, size, bold, color }: Line) => {
    const scale = 4;
    const look = `${bold ? "bold " : ""}${size * scale}px Helvetica, Arial, sans-serif`;
    pen.font = look;
    canvas.width = Math.ceil(pen.measureText(text).width) + scale;
    canvas.height = Math.ceil(size * scale * 1.4);
    pen.fillStyle = "#fff";
    pen.fillRect(0, 0, canvas.width, canvas.height);
    pen.font = look;
    pen.fillStyle = color;
    pen.fillText(text, 0, size * scale * 1.05);
    const jpeg = Uint8Array.from(atob(canvas.toDataURL("image/jpeg", 0.9).split(",")[1]!), (byte) => byte.charCodeAt(0));
    const id = stream(`/Type /XObject /Subtype /Image /Width ${canvas.width} /Height ${canvas.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode`, jpeg);
    return { id, width: canvas.width / scale, height: canvas.height / scale, under: size * 0.35 };
  };

  const ids = pages.map((lines) => {
    const pictures: number[] = [];
    const drawn = lines.map((line) => {
      const { text, x, size, bold, color } = line;
      const y = height - line.y;
      const codes = [...text].map((letter) => letters.get(letter));
      if (codes.includes(undefined)) {
        const made = picture(line);
        pictures.push(made.id);
        // Darkening only, so its white paper doesn't cover the line above.
        return `q /Ink gs ${Math.min(made.width, line.width)} 0 0 ${made.height} ${x} ${y - made.under} cm /P${made.id} Do Q`;
      }
      pen.font = `${bold ? "bold " : ""}${size}px Helvetica, Arial, sans-serif`;
      const squeeze = Math.min(100, (100 * line.width) / Math.max(1, pen.measureText(text).width));
      const ink = [1, 3, 5].map((at) => (parseInt(color.slice(at, at + 2), 16) / 255).toFixed(3)).join(" ");
      return `BT ${ink} rg /${bold ? "B" : "H"} ${size} Tf ${squeeze.toFixed(1)} Tz 1 0 0 1 ${x} ${y} Tm <${codes.map((code) => code!.toString(16).padStart(2, "0")).join("")}> Tj ET`;
    });
    const content = stream("", utf8.encode(drawn.join("\n")));
    return add(
      `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${width} ${height}] /Contents ${content} 0 R /Resources << /ExtGState << /Ink << /BM /Multiply >> >> /Font << /H 3 0 R /B 4 0 R >> /XObject << ${pictures.map((id) => `/P${id} ${id} 0 R`).join(" ")} >> >> >>`,
    );
  });
  objects[1] = [utf8.encode(`<< /Type /Pages /Count ${ids.length} /Kids [${ids.map((id) => `${id} 0 R`).join(" ")}] >>`)];

  const parts: Uint8Array[] = [];
  let length = 0;
  const write = (part: string | Uint8Array) => {
    const bytes = typeof part === "string" ? utf8.encode(part) : part;
    parts.push(bytes);
    length += bytes.length;
  };
  write("%PDF-1.4\n%âãÏÓ\n");
  const places = objects.map((object, index) => {
    const at = length;
    write(`${index + 1} 0 obj\n`);
    object.forEach(write);
    write("\nendobj\n");
    return at;
  });
  const table = length;
  write(`xref\n0 ${objects.length + 1}\n0000000000 65535 f \n${places.map((at) => `${String(at).padStart(10, "0")} 00000 n \n`).join("")}`);
  write(`trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${table}\n%%EOF\n`);

  const all = new Uint8Array(length);
  parts.reduce((at, part) => (all.set(part, at), at + part.length), 0);
  return all;
}
