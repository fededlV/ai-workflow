// k6 smoke/load test starter aligned with spec NFR p95 latency budgets.
// Run locally: k6 run -e BASE_URL=http://localhost:8080 -e P95_MS=300 perf/smoke-load.js
import http from 'k6/http';
import { check, sleep } from 'k6';

const BASE_URL = __ENV.BASE_URL || 'http://localhost:8080';
const P95_MS = Number(__ENV.P95_MS || 300);

export const options = {
  vus: 5,
  duration: '30s',
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: [`p(95)<${P95_MS}`],
  },
};

export default function () {
  const res = http.get(`${BASE_URL}/healthz`);
  check(res, {
    'healthz returns 200': (r) => r.status === 200,
  });
  sleep(1);
}
