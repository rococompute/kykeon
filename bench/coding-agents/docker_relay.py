"""Run inside the dedicated Lima VM to reach the local benchmark fixture."""
import asyncio


async def relay(reader, writer):
    upstream, remote = await asyncio.open_connection("host.lima.internal", 18795)

    async def copy(source, dest):
        try:
            while data := await source.read(65536):
                dest.write(data)
                await dest.drain()
            dest.write_eof()
        except ConnectionError:
            pass

    try:
        await asyncio.gather(copy(reader, remote), copy(upstream, writer))
    finally:
        remote.close()
        writer.close()


async def main():
    server = await asyncio.start_server(relay, "192.168.64.1", 18795)
    async with server:
        await server.serve_forever()


asyncio.run(main())
