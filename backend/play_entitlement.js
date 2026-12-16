// Private verifier binding only. Never accept subscription state from mobile headers.
export async function checkPlay(token, binding, now, allowSandbox) {
  const denied = { code: 'SUBSCRIPTION_INVALID' };
  if (!/^[A-Za-z0-9._~-]{12,4096}$/.test(token)) return denied;
  try {
    if (!binding) return { code: 'GUARD_UNAVAILABLE' };
    const response = await binding.fetch('https://play-verifier.internal/subscription', {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(10000),
      headers: { 'content-type': 'application/json' }, body: JSON.stringify({ token }),
    });
    if (response.status === 404 || response.status === 410) return denied;
    if (!response.ok) return { code: 'GUARD_UNAVAILABLE' };
    const data = await response.json();
    if (data.packageName !== 'com.datewise.ai' || data.productId !== 'datewise_premium_monthly' ||
        data.verified !== true || typeof data.test !== 'boolean' || (data.test && !allowSandbox) ||
        !Number.isSafeInteger(data.expiresAt) || !/^[a-f0-9]{64}$/.test(data.subscriptionHash)) return denied;
    if (data.expiresAt <= now) return { code: 'SUBSCRIPTION_EXPIRED' };
    return { tx: { originalTransactionId: 'play:' + data.subscriptionHash, transactionId: 'play:' + data.subscriptionHash,
      environment: data.test ? 'Sandbox' : 'Production', expiresDate: data.expiresAt } };
  } catch {
    return { code: 'GUARD_UNAVAILABLE' };
  }
}
