import { relayOrigin } from "../communities/destination";

/** The distributor pins the destination. Channel names and messages never supply URLs. */
export function parseVideoRoom(raw = "") {
  if (!raw.trim()) return undefined;
  try {
    const { community, channelId, url } = JSON.parse(raw);
    if (
      typeof channelId !== "string" ||
      !channelId.trim() ||
      typeof url !== "string" ||
      url.length > 2048 ||
      !/^https:\/\/[^/?#@\\\s]+\/[^?#\\\s]+$/i.test(url)
    )
      throw new Error();
    const room = new URL(url);
    if (room.pathname === "/") throw new Error();
    return { origin: relayOrigin(community), channelId, url: room.href };
  } catch {
    throw new Error(
      "BUZZ_VIDEO_HUDDLE requires a community origin, channelId and HTTPS room URL without credentials, query or fragment.",
    );
  }
}
