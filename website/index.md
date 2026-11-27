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

It's available on both android and ios, right now. It's free to try. If you decide to keep it (and we think you will) we'll ask for 3.50.

<style>
  .stores { display: flex; flex-wrap: wrap; gap: 0.75rem; align-items: center; margin: 1rem 0 2.5rem; }
  .stores img { height: 52px; width: auto; display: block; }
  .android-text { display: none; font-size: 0.95rem; margin-top: -0.75rem; }
  .apple .stores .play { display: none; }
  .apple .android-text { display: block; }
  dialog { max-width: 36rem; border: none; border-radius: 11px; padding: 1.5rem; }
  dialog::backdrop { background: rgba(0, 0, 0, 0.5); }
  dialog button { margin-left: 0; margin-top: 1rem; padding: 0.4rem 1rem; }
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
