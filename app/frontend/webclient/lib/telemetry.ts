/**
 * Lightweight, best-effort telemetry queue.
 *
 * Telemetry must never break the UI: events are buffered, flushed in batches
 * and silently dropped if the endpoint is unavailable. Every event carries a
 * client-generated id so the server can deduplicate retries.
 */

export interface TelemetryProperties {
  [key: string]: string | number | null | undefined;
}

interface TelemetryEvent {
  event_type: string;
  client_event_id: string;
  occurred_at: string;
  content_id?: string | null;
  episode_id?: string | null;
  properties: TelemetryProperties;
}

const ENDPOINT = '/events/batch';
const MAX_QUEUE = 50;
const FLUSH_INTERVAL_MS = 5000;

let queue: TelemetryEvent[] = [];
let flushTimer: ReturnType<typeof setTimeout> | null = null;
let started = false;

function eventId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `evt-${Date.now()}-${Math.random().toString(36).slice(2)}`;
}

export function track(
  eventType: string,
  properties: TelemetryProperties = {},
  context: { contentId?: string | number | null; episodeId?: string | number | null } = {}
): void {
  if (!started) startTelemetry();

  queue.push({
    event_type: eventType,
    client_event_id: eventId(),
    occurred_at: new Date().toISOString(),
    content_id: context.contentId != null ? String(context.contentId) : null,
    episode_id: context.episodeId != null ? String(context.episodeId) : null,
    properties,
  });

  if (queue.length >= MAX_QUEUE) flush();
  else if (flushTimer === null) {
    flushTimer = setTimeout(() => flush(), FLUSH_INTERVAL_MS);
  }
}

export function flush(): void {
  if (flushTimer !== null) {
    clearTimeout(flushTimer);
    flushTimer = null;
  }
  if (queue.length === 0) return;

  const events = queue;
  queue = [];

  const csrfToken = document.querySelector('meta[name="csrf-token"]')?.getAttribute('content') || '';
  fetch(ENDPOINT, {
    method: 'POST',
    credentials: 'same-origin',
    headers: {
      'Content-Type': 'application/json',
      'X-CSRF-TOKEN': csrfToken,
    },
    body: JSON.stringify({ events }),
  }).catch(() => { /* telemetry is best-effort */ });
}

function datasetProperties(element: HTMLElement): TelemetryProperties {
  const data = element.dataset;
  const properties: TelemetryProperties = {};
  if (data.section) properties.section = data.section;
  if (data.position) properties.position = Number(data.position);
  if (data.imageVariantId) properties.image_variant_id = data.imageVariantId;
  return properties;
}

function startAutoTracking(): void {
  if (typeof IntersectionObserver === 'undefined' || typeof MutationObserver === 'undefined') return;

  const seen = new WeakSet<Element>();
  const observer = new IntersectionObserver((entries) => {
    entries.forEach((entry) => {
      if (!entry.isIntersecting || seen.has(entry.target)) return;
      seen.add(entry.target);
      observer.unobserve(entry.target);

      const element = entry.target as HTMLElement;
      track('impression', datasetProperties(element), {
        contentId: element.dataset.contentId,
        episodeId: element.dataset.episodeId,
      });
    });
  }, { threshold: 0.5 });

  const observeNewElements = () => {
    document.querySelectorAll<HTMLElement>('[data-track-impression]').forEach((element) => {
      if (seen.has(element)) return;
      observer.observe(element);
    });
  };

  new MutationObserver(observeNewElements).observe(document.body, { childList: true, subtree: true });
  observeNewElements();

  document.addEventListener('click', (event) => {
    const target = (event.target as Element | null)?.closest<HTMLElement>('[data-track-click]');
    if (!target) return;
    track(target.dataset.trackClick || 'content_click', datasetProperties(target), {
      contentId: target.dataset.contentId,
      episodeId: target.dataset.episodeId,
    });
  }, true);
}

export function startTelemetry(): void {
  if (started || typeof document === 'undefined') return;
  started = true;

  const initialize = () => {
    startAutoTracking();
    window.addEventListener('beforeunload', () => flush());
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState === 'hidden') flush();
    });
  };

  if (document.body) initialize();
  else document.addEventListener('DOMContentLoaded', initialize, { once: true });
}

export default { track, flush, startTelemetry };
