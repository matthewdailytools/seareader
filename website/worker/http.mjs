export const MIB = 1024 * 1024;

export class HttpError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
  }
}

export const error = (status, code) => new HttpError(status, code);

export function json(data, status = 200, extra = {}) {
  return Response.json(data, {
    status,
    headers: {
      "Cache-Control": "private, no-store",
      "X-Content-Type-Options": "nosniff",
      ...extra,
    },
  });
}

export async function readJson(request, limit = 64 * 1024) {
  if (!/^application\/json(?:\s*;|$)/i.test(request.headers.get("Content-Type") ?? "")) {
    throw error(415, "invalid_content_type");
  }
  if (!request.body) throw error(400, "invalid_request");

  const reader = request.body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let size = 0;
  let text = "";
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > limit) throw error(413, "request_too_large");
      text += decoder.decode(value, { stream: true });
    }
    return JSON.parse(text + decoder.decode());
  } catch (cause) {
    await reader.cancel().catch(() => {});
    if (cause instanceof HttpError) throw cause;
    throw error(400, "invalid_request");
  } finally {
    reader.releaseLock();
  }
}
