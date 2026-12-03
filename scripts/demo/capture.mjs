// Capture the README screenshots and demo video from a running glisk.
//
// usage: node capture.mjs <outdir>
//   GLISK_URL       (default http://127.0.0.1:8080)
//   GLISK_PASSWORD  (default demo)
//
// The server should be scanning the fixture from fixture.sh with
// ROOTS=.../workstation,.../games,.../datasets. Writes <outdir>/*.png and <outdir>/demo.webm.
//
// The clock and the per-volume disk figures are pinned so a capture only
// changes when the UI does: the browser's Date is frozen, and the status
// objects in API responses are rewritten with a fixed scan time and a
// plausible disk (the fixture is sparse, so the runner's real disk would show
// numbers that make no sense next to terabytes of mapped data).
import { mkdirSync, readdirSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { chromium } from "playwright";

const BASE = process.env.GLISK_URL ?? "http://127.0.0.1:8080";
const PASSWORD = process.env.GLISK_PASSWORD ?? "demo";
const OUT = process.argv[2] ?? "out";

const VIEWPORT = { width: 1380, height: 800 };
const NOW = Date.parse("2026-05-31T09:41:00+01:00");
const TB = 1000 ** 4;

// Fake disk per volume: the mapped tree plus some "other" usage, on a disk
// sized so the capacity bar shows something realistic.
const DISKS = {
    workstation: { total: 1 * TB, other: 0.14 * TB },
    games: { total: 2 * TB, other: 0.02 * TB },
    datasets: { total: 4 * TB, other: 0.21 * TB },
};

function pinStatus(s) {
    if (!s || typeof s !== "object") return s;
    const disk = DISKS[s.id];
    const out = {
        ...s,
        lastScanUnix: s.lastScanUnix ? Math.floor(NOW / 1000) - 6 * 3600 - 1260 : 0,
        // 02:00 the next night, local time (the context's timezone is London).
        nextScanUnix: Math.floor(Date.parse("2026-06-01T02:00:00+01:00") / 1000),
        durationSec: s.lastScanUnix ? 754.2 : 0,
    };
    if (disk && s.totalBytes) {
        const used = s.totalBytes + disk.other * 1;
        out.diskTotal = disk.total;
        out.diskUsed = used;
        out.diskFree = Math.max(0, disk.total * 0.98 - used); // ~2% reserved
    }
    return out;
}

function pinBody(url, body) {
    if (url.pathname === "/api/volumes") {
        return body.map((v) => ({ ...v, status: pinStatus({ id: v.id, ...v.status }) }));
    }
    if (url.pathname === "/api/status") {
        return pinStatus({ id: url.searchParams.get("vol"), ...body });
    }
    if (url.pathname === "/api/tree" || url.pathname === "/api/rescan-folder") {
        return { ...body, status: pinStatus({ id: url.searchParams.get("vol"), ...body.status }) };
    }
    return body;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// A visible pointer for the recording: headless Chrome draws no cursor, so the
// video would otherwise show things reacting to nothing. Follows mouse events
// and pulses on click.
const CURSOR = `
addEventListener("DOMContentLoaded", () => {
    // The film-grain overlay is near invisible but turns every frame into
    // fresh noise once the video is compressed, which bloats the GIF.
    const st = document.createElement("style");
    st.textContent = ".grain { display: none !important; }";
    document.head.append(st);
    const c = document.createElement("div");
    c.innerHTML = '<svg width="22" height="22" viewBox="0 0 22 22"><path d="M3 2l14 9-6.2 1.3L7.4 18z" fill="#fff8ee" stroke="#0c0d10" stroke-width="1.4" stroke-linejoin="round"/></svg>';
    Object.assign(c.style, {
        position: "fixed", left: "0", top: "0", zIndex: "2147483647",
        pointerEvents: "none", transform: "translate(-100px,-100px)",
        filter: "drop-shadow(0 1px 2px rgba(0,0,0,.6))",
    });
    const ring = document.createElement("div");
    Object.assign(ring.style, {
        position: "fixed", left: "-14px", top: "-14px", width: "28px", height: "28px",
        borderRadius: "50%", border: "2px solid rgba(232,176,96,.9)", zIndex: "2147483646",
        pointerEvents: "none", opacity: "0", transition: "opacity .45s, transform .45s",
    });
    document.body.append(ring, c);
    let x = -100, y = -100;
    addEventListener("mousemove", (e) => {
        x = e.clientX; y = e.clientY;
        c.style.transform = "translate(" + (x - 3) + "px," + (y - 2) + "px)";
    }, true);
    addEventListener("mousedown", () => {
        ring.style.transition = "none";
        ring.style.opacity = "1";
        ring.style.transform = "translate(" + x + "px," + y + "px) scale(.4)";
        requestAnimationFrame(() => requestAnimationFrame(() => {
            ring.style.transition = "opacity .45s, transform .45s";
            ring.style.opacity = "0";
            ring.style.transform = "translate(" + x + "px," + y + "px) scale(1.4)";
        }));
    }, true);
});
`;

// Seeded jitter, so the tour moves the same way on every run.
let seed = 1;
function rnd() {
    seed = (seed * 16807) % 2147483647;
    return (seed - 1) / 2147483646;
}
const between = (lo, hi) => lo + (hi - lo) * rnd();

// Human-ish pointer: eased moves along a gently bowed curve, at a speed that
// grows with distance, then a beat before clicking.
const pointer = { x: VIEWPORT.width * 0.62, y: VIEWPORT.height + 30 };

async function moveTo(page, x, y) {
    const dx = x - pointer.x;
    const dy = y - pointer.y;
    const dist = Math.hypot(dx, dy);
    const steps = Math.max(8, Math.round(dist / 14));
    const bow = between(-0.18, 0.18) * dist; // sideways bulge of the path
    const nx = dist ? -dy / dist : 0;
    const ny = dist ? dx / dist : 0;
    for (let i = 1; i <= steps; i++) {
        const t = i / steps;
        const e = t < 0.5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2; // ease in-out
        const arc = Math.sin(Math.PI * e) * bow;
        await page.mouse.move(pointer.x + dx * e + nx * arc, pointer.y + dy * e + ny * arc);
        await sleep(between(9, 16));
    }
    pointer.x = x;
    pointer.y = y;
}

// target picks a point inside a locator's box, a little off centre like a
// person would, or at fx/fy (fractions of the box) when given.
async function target(locator, fx, fy) {
    const b = await locator.boundingBox();
    if (!b) throw new Error(`no box for ${locator}`);
    return [
        b.x + b.width * (fx ?? between(0.35, 0.65)),
        b.y + b.height * (fy ?? between(0.35, 0.65)),
    ];
}

async function hover(page, locator, fx, fy) {
    const [x, y] = await target(locator, fx, fy);
    await moveTo(page, x, y);
}

async function humanClick(page, locator, fx, fy) {
    await hover(page, locator, fx, fy);
    await sleep(between(140, 320));
    await page.mouse.down();
    await sleep(between(60, 110));
    await page.mouse.up();
}

const pause = (lo, hi) => sleep(between(lo, hi));

async function newPage(browser, { video } = {}) {
    const context = await browser.newContext({
        viewport: VIEWPORT,
        deviceScaleFactor: video ? 1 : 2,
        timezoneId: "Europe/London",
        locale: "en-GB",
        colorScheme: "dark",
        ...(video ? { recordVideo: { dir: join(OUT, ".video"), size: VIEWPORT } } : {}),
    });
    await context.clock.setFixedTime(NOW);
    await context.route(/\/api\/(volumes|status|tree|rescan-folder)/, async (route) => {
        const res = await route.fetch();
        const url = new URL(route.request().url());
        let body = await res.json();
        body = pinBody(url, body);
        await route.fulfill({ response: res, json: body });
    });

    if (video) await context.addInitScript(CURSOR);

    // Log in through the API so the recording doesn't open on the login page.
    const login = await context.request.post(`${BASE}/login`, {
        form: { password: PASSWORD },
        maxRedirects: 0,
    });
    if (login.status() !== 303) throw new Error(`login failed: ${login.status()}`);

    const page = await context.newPage();
    page.on("pageerror", (e) => {
        throw new Error(`page error: ${e.message}`);
    });
    return { context, page };
}

// scanAll triggers a scan of every volume (the server never scans on start)
// and waits for each to finish.
async function scanAll(request) {
    const vols = await (await request.get(`${BASE}/api/volumes`)).json();
    for (const v of vols) {
        await request.post(`${BASE}/api/rescan?vol=${encodeURIComponent(v.id)}`);
    }
    for (const v of vols) {
        for (let i = 0; ; i++) {
            const s = await (await request.get(`${BASE}/api/status?vol=${encodeURIComponent(v.id)}`)).json();
            if (s.hasData && !s.scanning) break;
            if (i > 600) throw new Error(`scan of ${v.id} did not finish`);
            await sleep(100);
        }
    }
}

// settle waits for the chart to draw and any zoom transition (1.8s) to end.
async function settle(page, ms = 2200) {
    await page.waitForSelector(".sunburst svg, .treemap svg");
    await sleep(ms);
}

const row = (page, name) => page.locator(".insp-list .row", { hasText: name }).first();
const tab = (page, name) => page.getByRole("tab", { name, exact: true });

async function screenshots(browser) {
    const { context, page } = await newPage(browser);
    const shot = (name) => page.screenshot({ path: join(OUT, `${name}.png`) });

    await scanAll(context.request);
    await page.goto(`${BASE}/#workstation`);

    await tab(page, "sunburst").click();
    await settle(page);
    await shot("sunburst");

    await row(page, "Code").click();
    await settle(page);
    await shot("sunburst-zoomed");

    await tab(page, "/games").click();
    await settle(page);
    await shot("games");

    await tab(page, "/datasets").click();
    await tab(page, "treemap").click();
    await settle(page);
    await shot("treemap");

    await tab(page, "sunburst").click(); // leave the saved view as the default
    await context.close();
}

// tour records a short walk through the UI for the README GIF, moving and
// pausing roughly like a person exploring it for the first time.
async function tour(browser) {
    const { context, page } = await newPage(browser, { video: true });
    const recording = Date.now();
    await page.goto(`${BASE}/#workstation`);
    await settle(page, 600);
    // The GIF starts here, once the chart is drawn; run.sh trims the rest.
    const start = (Date.now() - recording) / 1000;

    const sun = page.locator(".sunburst svg");
    const label = (name) => page.locator(".stage svg text").filter({ hasText: new RegExp(`^${name}$`) }).first();

    // Look around: drift over a few wedges and let the read-out follow.
    await pause(500, 800);
    await hover(page, label("VMs"));
    await pause(700, 1000);
    await hover(page, label("Docker"));
    await pause(500, 800);
    await hover(page, label(".cache"));
    await pause(500, 800);
    await hover(page, label("Code"));
    await pause(600, 900);

    // Dive into Code, then into the Python sandbox from the contents panel.
    await humanClick(page, label("Code"));
    await settle(page, 1600);
    await hover(page, page.locator(".insp-list .row").first());
    await pause(500, 800);
    await humanClick(page, page.locator(".insp-list .row", { hasText: "ml-sandbox" }));
    await settle(page, 1600);
    await pause(400, 700);

    // Climb back out by clicking the centre.
    const box = await sun.boundingBox();
    await moveTo(page, box.x + box.width / 2 + between(-12, 12), box.y + box.height / 2 + between(-12, 12));
    await pause(250, 400);
    await page.mouse.down();
    await sleep(80);
    await page.mouse.up();
    await settle(page, 1400);
    await humanClick(page, page.locator(".breadcrumb button").first());
    await settle(page, 1400);

    // A very different shape: the games volume.
    await humanClick(page, tab(page, "/games"));
    await settle(page, 1000);
    await hover(page, label("Library"));
    await pause(900, 1300);

    // And the datasets volume, as a treemap.
    await humanClick(page, tab(page, "/datasets"));
    await settle(page, 600);
    await humanClick(page, tab(page, "treemap"));
    await settle(page, 1000);
    await hover(page, label("imagery"), 0.5, 0.5);
    await pause(700, 1000);
    await humanClick(page, label("checkpoints"), 0.5, 0.5);
    await settle(page, 1400);
    await hover(page, label("vision-large"), 0.5, 0.5);
    await pause(900, 1300);
    await humanClick(page, page.locator(".breadcrumb button").first());
    await settle(page, 1000);
    await humanClick(page, tab(page, "sunburst"));
    await settle(page, 1200);
    await moveTo(page, VIEWPORT.width * 0.62, VIEWPORT.height + 30);
    await pause(800, 800);

    const video = page.video();
    await context.close();
    renameSync(await video.path(), join(OUT, "demo.webm"));
    writeFileSync(join(OUT, "demo.start"), start.toFixed(2));
    rmSync(join(OUT, ".video"), { recursive: true, force: true });
}

mkdirSync(OUT, { recursive: true });
const browser = await chromium.launch();
try {
    await screenshots(browser);
    await tour(browser);
} finally {
    await browser.close();
}
console.log(`captured: ${readdirSync(OUT).join(", ")}`);
