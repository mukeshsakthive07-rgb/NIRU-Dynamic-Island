setInterval(() => {
  const media = document.querySelector("video, audio");
  const md = navigator.mediaSession && navigator.mediaSession.metadata;
  if (!media && !md) return;
  if (media && media.paused) return;

  const payload = {
    title: (md && md.title) || document.title.replace(" - YouTube", "").replace(" - YouTube Music", ""),
    artist: (md && md.artist) || location.hostname,
    artwork: (md && md.artwork && md.artwork.length) ? md.artwork[md.artwork.length - 1].src : "",
    isPlaying: media ? !media.paused : true,
    position: media ? media.currentTime : 0,
    duration: (media && isFinite(media.duration)) ? media.duration : 0,
    source: "Safari"
  };

  browser.runtime.sendMessage(payload).catch(() => {});
}, 1500);
