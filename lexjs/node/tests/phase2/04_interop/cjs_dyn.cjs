async function run() {
  const m = await import('./reexp.mjs');
  console.log('cjs_dyn_import=' + m.alpha + ':' + m.beta + ':' + m.gamma);
}
run();
