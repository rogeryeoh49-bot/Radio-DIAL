import Foundation

enum BilibiliBridge {
    static let world = "RadioDial.Bilibili.Media"
    static func script(position: Double?) -> String { #"""
    (() => {
      const send = message => window.webkit.messageHandlers.biliMedia.postMessage(message);
      const events = ["loadedmetadata", "durationchange", "loadeddata", "canplay", "playing",
        "play", "pause", "waiting", "stalled", "seeking", "seeked", "ended", "timeupdate",
        "progress", "volumechange", "emptied", "error"];
      let video = null, number = 0, lastUpdate = -Infinity, buffering = false;
      const finite = value => Number.isFinite(value) ? value : null;
      const ranges = list => Array.from({length: list.length}, (_, i) => [list.start(i), list.end(i)]);
      function report(event) {
        if (!video) return;
        send({ event, element: number, time: finite(video.currentTime), duration: finite(video.duration),
          paused: video.paused, ended: video.ended, seeking: video.seeking, buffering,
          ready: video.readyState, muted: video.muted, volume: video.volume, visibility: document.visibilityState,
          width: video.videoWidth, height: video.videoHeight, seekable: ranges(video.seekable),
          error: video.error && `MediaError ${video.error.code}: ${video.error.message}` });
      }
      // Match the YouTube cold start using the real duration and playback clock.
      const requested = \#(position.map { String($0) } ?? "null");
      const tolerance = requested === null ? 5 : 2;
      let starting = true, firstTime, destination, fallback;
      function finishStart() {
        clearTimeout(fallback);
        starting = false;
        video.muted = false;
        report(video.paused ? "pause" : "playing");
      }
      function prepareStart(event) {
        if (!starting || event === "error") return false;
        if (event === "pause") return false;
        if (video.paused) return true;
        if (event !== "playing" && event !== "timeupdate" && event !== "seeked") return true;
        const time = video.currentTime, duration = video.duration;
        if (!Number.isFinite(duration) || duration <= 0 || video.seeking) return true;
        if (destination !== undefined) {
          if (Math.abs(time - destination) < tolerance && video.readyState >= 3) finishStart();
          return true;
        }
        firstTime ??= time;
        if (time - firstTime < 0.5) return true;
        if (requested === null && duration <= 10) { finishStart(); return true; }
        destination = requested === null
          ? 1 + Math.floor(Math.random() * (Math.floor(duration) - 8))
          : Math.min(requested, Math.max(0, duration - 1));
        const target = video;
        fallback = setTimeout(() => {
          if (target !== video || !starting) return;
          if (Math.abs(video.currentTime - destination) >= tolerance || video.readyState < 3) {
            if (requested === null) destination = time;
            video.currentTime = destination;
          } else finishStart();
        }, 4500);
        try { video.currentTime = destination; } catch { if (requested === null) finishStart(); else report("error"); }
        return true;
      }
      function onEvent(event) {
        if (prepareStart(event.type)) return;
        if (event.type === "waiting" || event.type === "stalled") buffering = true;
        if (["playing", "canplay", "pause", "ended", "emptied"].includes(event.type)) buffering = false;
        if (["timeupdate", "progress"].includes(event.type)) {
          const now = performance.now();
          if (now - lastUpdate < 240) return;
          lastUpdate = now;
        }
        report(event.type);
      }
      function attach() {
        if (video?.isConnected) return;
        const next = document.querySelector("video");
        if (next === video) return;
        for (const type of events) video?.removeEventListener(type, onEvent);
        video = next;
        buffering = false;
        if (video) {
          number++;
          for (const type of events) video.addEventListener(type, onEvent);
          report("attached");
        } else {
          send({event: "detached"});
        }
      }
      new MutationObserver(attach).observe(document, {subtree: true, childList: true});
      document.addEventListener("visibilitychange", () => report("visibility"));
      attach();
      globalThis.biliMedia = {
        async command(action, time) {
          attach();
          const target = video;
          if (!target || target.readyState < 1) throw new Error("No ready HTML video in the top-level document");
          if (action === "play") {
            await target.play();
          } else if (action === "pause") {
            target.pause();
          } else if (action === "seek") {
            if (starting) {
              clearTimeout(fallback);
              starting = false;
              target.muted = false;
            }
            if (!Number.isFinite(time) || time < 0 || time >= target.duration ||
                !ranges(target.seekable).some(([from, to]) => time >= from && time <= to)) {
              throw new Error("Timestamp is outside the reported seekable range");
            }
            const before = target.currentTime;
            const wasPaused = target.paused;
            await new Promise((resolve, reject) => {
              const finish = error => {
                clearTimeout(timeout);
                target.removeEventListener("seeked", done);
                error ? reject(error) : resolve();
              };
              const done = () => finish();
              const timeout = setTimeout(() => finish(new Error("No seeked event within 12 seconds")), 12000);
              target.addEventListener("seeked", done);
              try {
                target.currentTime = time;
                if (!target.seeking && Math.abs(target.currentTime - time) < 0.15) done();
              } catch (error) { finish(error); }
            });
            if (video !== target || !target.isConnected) throw new Error("The video element changed during seek");
            const actual = target.currentTime;
            if (Math.abs(actual - time) > 0.75 || target.paused !== wasPaused) {
              throw new Error(`Requested ${time}, reached ${actual}, paused ${wasPaused} → ${target.paused}`);
            }
            return {before, actual, paused: target.paused, element: number};
          }
          return {actual: target.currentTime, paused: target.paused, element: number};
        }
      };
    })();
    """# }
}
