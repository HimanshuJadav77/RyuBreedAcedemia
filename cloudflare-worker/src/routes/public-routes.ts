import { SUBSCRIPTION_PLANS } from '../config';
import { jsonResponse } from '../utils/response';
import { nowIso } from '../utils/dates';

export function handleHealth(origin = '*'): Response {
  return jsonResponse(
    {
      success: true,
      status: 'healthy',
      service: 'ryubreed-subscription-api',
      timestamp: nowIso(),
    },
    200,
    origin
  );
}

export function handlePlans(origin = '*'): Response {
  return jsonResponse(
    {
      success: true,
      plans: SUBSCRIPTION_PLANS,
      trialDurationDays: 7,
    },
    200,
    origin
  );
}

