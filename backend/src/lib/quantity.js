import { z } from 'zod';

// Quantities are stored as DECIMAL(12, 3). In JSON they travel as numbers with up to 3 decimals.
export const quantity = z
  .number()
  .refine((v) => Math.abs(v * 1000 - Math.round(v * 1000)) < 1e-6, { message: 'At most 3 decimal places' })
  .refine((v) => Math.abs(v) < 1e9, { message: 'Quantity is too large' });

export function toDecimalString(value) {
  return value.toFixed(3);
}

export function toNumber(decimal) {
  return decimal === null || decimal === undefined ? decimal : Number(decimal);
}
