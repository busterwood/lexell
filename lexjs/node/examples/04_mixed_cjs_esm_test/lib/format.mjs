import math from './math.cjs';

export function formatSummary(a, b, n) {
  return `sum(${a},${b})=${math.add(a, b)} fact(${n})=${math.factorial(n)}`;
}

export { math };
