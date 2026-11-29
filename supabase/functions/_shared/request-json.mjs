export class RequestBodyTooLarge extends Error {}

export async function readBoundedJson(request, maxBytes) {
  if (Number(request.headers.get('Content-Length')) > maxBytes) {
    throw new RequestBodyTooLarge();
  }
  if (!request.body) return undefined;
  const reader = request.body.getReader();
  const decoder = new TextDecoder('utf-8', {fatal: true});
  let text = '';
  let bytesRead = 0;
  let complete = false;
  try {
    while (true) {
      const {done, value} = await reader.read();
      if (done) {
        complete = true;
        break;
      }
      bytesRead += value.byteLength;
      if (bytesRead > maxBytes) throw new RequestBodyTooLarge();
      text += decoder.decode(value, {stream: true});
    }
    return JSON.parse(text + decoder.decode());
  } finally {
    if (!complete) void reader.cancel().catch(() => {});
    reader.releaseLock();
  }
}
