import fs from 'node:fs/promises';
import path from 'node:path';
import multer from 'multer';
import { config } from '../../config.js';
import { AppError } from '../../errors.js';

// The file stays in memory until the request is checked; only then is it written to disk.
const multipart = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: config.maxUploadBytes, files: 1, fields: 0 },
}).single('file');

// The type is taken from the file contents, not from the name or header the client sent.
const SIGNATURES = [
  { mimeType: 'image/jpeg', extension: 'jpg', bytes: [0xff, 0xd8, 0xff] },
  { mimeType: 'image/png', extension: 'png', bytes: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a] },
];

export function detectImage(buffer) {
  return SIGNATURES.find(({ bytes }) => bytes.every((b, i) => buffer[i] === b));
}

export function receivePhoto(req, res, next) {
  multipart(req, res, (err) => {
    if (err instanceof multer.MulterError) {
      if (err.code === 'LIMIT_FILE_SIZE') {
        return next(
          new AppError(413, 'FILE_TOO_LARGE', `The photo must be at most ${config.maxUploadBytes / 1024 / 1024} MB`),
        );
      }
      return next(new AppError(400, 'INVALID_UPLOAD', 'Send one photo in the multipart field "file"'));
    }
    if (err) {
      return next(err);
    }
    if (!req.file) {
      return next(new AppError(400, 'FILE_REQUIRED', 'Send one photo in the multipart field "file"'));
    }
    const image = detectImage(req.file.buffer);
    if (!image) {
      return next(new AppError(415, 'UNSUPPORTED_FILE_TYPE', 'Only JPEG and PNG photos are accepted'));
    }
    req.photo = { buffer: req.file.buffer, mimeType: image.mimeType, extension: image.extension };
    return next();
  });
}

export async function savePhoto(fileName, buffer) {
  await fs.mkdir(config.uploadDir, { recursive: true });
  await fs.writeFile(path.join(config.uploadDir, fileName), buffer, { flag: 'wx' });
}

export async function removePhoto(fileName) {
  await fs.rm(path.join(config.uploadDir, fileName), { force: true });
}

export function photoPath(fileName) {
  return path.join(config.uploadDir, fileName);
}
