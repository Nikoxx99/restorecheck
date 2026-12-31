// Tells Bing and the other IndexNow engines that the pages changed. Run it after a deploy.
const host = "restorecheck.nicodelatam.com";
const key = "1c175eca204afc8cabf0f3fc49c2d0b5"; // public by design: the engines read it from the site
const xml = await (await fetch(`https://${host}/sitemap.xml`)).text();
const urlList = [...xml.matchAll(/<loc>(.+?)<\/loc>/g)].map((m) => m[1]);
const r = await fetch("https://api.indexnow.org/indexnow", {
  method: "POST",
  headers: { "content-type": "application/json; charset=utf-8" },
  body: JSON.stringify({ host, key, keyLocation: `https://${host}/${key}.txt`, urlList }),
});
console.log(r.status, `${urlList.length} pages`);
if (!r.ok) process.exit(1);
