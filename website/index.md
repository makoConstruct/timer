# Mako's Timer: Timer of Time

It's just a timer app, but it is the best timer app.

- It only takes one or two keypresses to create and launch a new timer. This is a 3x ergonomic improvement over any other timer app.

- It's comfortably usable one-handed. Everything interactive sits at the bottom half of the phone.

- The timers are visually compact and color-coded, so you can easily find and reuse the timers you'll need often.

- No interaction is required to dismiss or clean up a timer after it's sounded. In most apps, alarms will keep sounding until the user gets their phone out and interacts with the app, and for many users, that's just an inconvenience, so we make it optional. Our alarms ring once and then shut up. Deletion of old timers happens when new timers are created, but you can pin timers or disable autodeletion if you wish.

As far as we're aware, no other timer app has any of these qualities, let alone all of them.

It also has a special feature called "timercules". Timercules are composite timers that other timers can be dragged into. There are a few different kinds. "Sequence" timercules can be used for timing multi-stage cooking processes, or complex exercise routines. "Cycle" timercules can repeat, which can be used to make, for instance, pomodoro timers. Parallel timercules are a bit more obscure, but if you experiment a lot with recipes, you'll find a use for them.

And of course, we do have stopwatches.

For no reason, it comes with two games. The games are each about time. One of the games is very simple, and the other is very complex. They're both unique.

It's also just beautiful. Every event within the app animates smoothly, for visual clarity.

It's available on android, right now. It's free to try. If you decide to keep it (and we think you will) we'll ask for 3.50.

<style>
  .stores { display: flex; flex-wrap: wrap; gap: 0.75rem; align-items: center; margin: 1rem 0 2.5rem; }
  .stores img { height: 52px; width: auto; display: block; }
  .android-text { display: none; font-size: 0.95rem; margin-top: -0.75rem; }
  .apple .stores .play { display: none; }
  .apple .android-text { display: block; }
  #apple_error {
    box-sizing: border-box;
    width: min(320px, calc(100vw - 56px));
    max-width: none;
    height: fit-content;
    max-height: calc(100dvh - 96px);
    position: fixed;
    inset: 0;
    margin: auto;
    display: flex;
    flex-direction: column;
    overflow-y: auto;
    overscroll-behavior: contain;
    scrollbar-width: thin;
    padding: 16px 16px 0;
    border: none;
    border-radius: 40px;
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Inter", "Helvetica Neue", sans-serif;
    -webkit-font-smoothing: antialiased;
    text-align: left;
    color: #000;
    background: #fff;
    box-shadow: 0 12px 48px rgba(0, 0, 0, 0.18);
    transition: opacity 0.2s ease, scale 0.4s cubic-bezier(0.2, 0.9, 0.25, 1), display 0.2s allow-discrete, overlay 0.2s allow-discrete;
  }
  #apple_error:not([open]) { display: none; opacity: 0; }
  @starting-style { #apple_error[open] { opacity: 0; scale: 1.15; } }
  #apple_error::backdrop {
    background: rgba(0, 0, 0, 0.2);
    transition: background 0.2s ease, display 0.2s allow-discrete, overlay 0.2s allow-discrete;
  }
  #apple_error:not([open])::backdrop { background: transparent; }
  @starting-style { #apple_error[open]::backdrop { background: transparent; } }
  #apple_error h1 {
    margin: 0;
    padding: 8px 8px 0;
    font-family: inherit;
    font-size: 17px;
    font-weight: 600;
    line-height: 22px;
    letter-spacing: -0.43px;
    color: inherit;
  }
  #apple_error p {
    margin: 6px 0 0;
    padding: 0 8px;
    font-size: 15px;
    line-height: 20px;
    letter-spacing: -0.23px;
    color: rgba(60, 60, 67, 0.6);
  }
  #apple_error p + p { margin-top: 20px; }
  #apple_error form {
    position: sticky;
    bottom: 0;
    margin: 0;
    padding: 22px 0 16px;
    background: inherit;
  }
  #apple_error button {
    display: block;
    width: 100%;
    height: 48px;
    margin: 0;
    padding: 0 16px;
    border: none;
    border-radius: 24px;
    font-family: inherit;
    font-size: 17px;
    font-weight: 500;
    line-height: 22px;
    letter-spacing: -0.43px;
    color: #000;
    background: rgba(120, 120, 128, 0.16);
    cursor: pointer;
    -webkit-tap-highlight-color: transparent;
    transition: background 0.15s ease;
  }
  #apple_error button:active { background: rgba(120, 120, 128, 0.3); }
  #apple_error button:focus-visible { outline: 2px solid #0088ff; outline-offset: 2px; }
  @media (prefers-color-scheme: dark) {
    #apple_error {
      color: #fff;
      background: #1c1c1e;
      box-shadow: 0 12px 48px rgba(0, 0, 0, 0.4);
    }
    #apple_error p { color: rgba(235, 235, 245, 0.6); }
    #apple_error button { color: #fff; background: rgba(118, 118, 128, 0.24); }
    #apple_error button:active { background: rgba(118, 118, 128, 0.4); }
  }
</style>
<script>
  // Apple-OS users (iOS or macOS, any browser) get the App Store badge only, with a text link to Android below.
  (function () {
    var ua = navigator.userAgent;
    var uad = navigator.userAgentData;
    var isApple =
      /iPhone|iPad|iPod|Macintosh|Mac OS X/.test(ua) ||
      (uad && uad.platform === 'macOS') ||
      (navigator.platform && /^(Mac|iPhone|iPad|iPod)/.test(navigator.platform));
    if (isApple) document.documentElement.classList.add('apple');
  })();
</script>
<div class="stores">
  <a href="https://apps.apple.com/app/makos-timer/id000000000" onclick="event.preventDefault(); document.getElementById('apple_error').showModal()"><img src="badges/app-store.svg" alt="Download on the App Store"></a>
  <a class="play" href="https://play.google.com/store/apps/details?id=org.dreamshrine.makos_timer"><img src="badges/google-play.svg" alt="Get it on Google Play"></a>
</div>
<p class="android-text">An <a href="https://play.google.com/store/apps/details?id=org.dreamshrine.makos_timer">Android version</a> is also available.</p>

<!-- why mention this on a product page? I do kind of want this to be an about page, but idk, we have one inside the app itself, anyone can view it. I will put it in the about page. -->
<!-- The [source code](https://github.com/makoConstruct/timer) is available under a [fair source](https://fair.io/about/) license. If you see any ways the app could be improved, we will try to materially support code contributions by compensating them in proportion to the contribution.-->
