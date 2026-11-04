import { AppError } from './errors';

export function assertRequiredString(value: unknown, fieldName: string): string {
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw new AppError(`Missing or invalid required field: ${fieldName}`, 400, 'INVALID_INPUT');
  }
  return value.trim();
}

export function assertRequiredNumber(value: unknown, fieldName: string, min = 0): number {
  if (typeof value !== 'number' || isNaN(value) || value < min) {
    throw new AppError(`Field ${fieldName} must be a number >= ${min}`, 400, 'INVALID_INPUT');
  }
  return value;
}

export function safeString(value: unknown): string {
  return typeof value === 'string' ? value.trim() : '';
}

