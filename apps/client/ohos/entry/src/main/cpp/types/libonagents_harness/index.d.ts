// Positive owner on enter, 0 on restart/leave, bytes on exchange.
// Negative values are the bounded status codes from onagents_mobile.h.
export const enter: (directory: string) => Promise<number>;
export const leave: (owner: number) => Promise<number>;
export const restart: (owner: number) => Promise<number>;
export const exchange: (owner: number, command: Uint8Array) => Promise<number | Uint8Array>;
