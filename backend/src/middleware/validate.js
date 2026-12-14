import { z } from 'zod';
import { ValidationError } from '../errors.js';

// Validated values are stored in req.validated because req.query is read-only in Express 5.
export function validate(schemas) {
  const parsers = Object.fromEntries(
    Object.entries(schemas).map(([part, shape]) => [part, z.object(shape).strict()]),
  );

  return (req, res, next) => {
    const validated = {};
    const issues = [];

    for (const [part, parser] of Object.entries(parsers)) {
      const result = parser.safeParse(req[part] ?? {});
      if (result.success) {
        validated[part] = result.data;
      } else {
        for (const issue of result.error.issues) {
          issues.push({ location: part, path: issue.path.join('.'), message: issue.message });
        }
      }
    }

    if (issues.length > 0) {
      return next(new ValidationError({ issues }));
    }
    req.validated = validated;
    return next();
  };
}
