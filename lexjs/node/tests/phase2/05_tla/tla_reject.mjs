await Promise.reject(new Error('tla-boom'));
console.log('UNREACHABLE');
