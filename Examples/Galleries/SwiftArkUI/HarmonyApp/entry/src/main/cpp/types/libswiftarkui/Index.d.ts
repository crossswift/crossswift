export const getSwiftSchemaJson: () => string;
export const mount: (hostSchemaJson: string, onBatch: (batchJson: string) => void) => string;
export const dispatchEvent: (eventJson: string) => number;
export const beginNewEpoch: () => number;
export const unmount: () => void;
