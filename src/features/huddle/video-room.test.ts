import { expect, it } from "vitest";
import { parseVideoRoom } from "./video-room";

it("rejects insecure or credential-bearing room settings without printing the input", () => {
  for (const url of [
    "http://meet.example.org/team",
    "https://secret@meet.example.org/team",
    "https://meet.example.org/team?pass=secret",
    "https://meet.example.org/team#secret",
  ]) {
    const raw = JSON.stringify({
      community: "https://chat.example.org",
      channelId: "team",
      url,
    });
    expect(() => parseVideoRoom(raw)).toThrow(
      /^BUZZ_VIDEO_HUDDLE (?!.*secret)/,
    );
  }
});
