import { createContext } from "react";
import type { Packet } from "./packet";

/**
 * Asks Swift what to draw, for a part that draws at every frame. `door` is the name of its own way in, such as `play` in
 * Packages/PoopalzPages/Sources/PagesDoor/ThrowingDoor.swift.
 */
export type Draw = (door: string, message: Record<string, unknown>) => Packet;

export const DrawContext = createContext<Draw | null>(null);
