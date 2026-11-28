export function GET(request: Request): Response {
  const message = new URL(request.url).searchParams.get("message");
  return Response.json({ message });
}
