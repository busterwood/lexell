import { Linter } from 'eslint';

const linter = new Linter();

const code = [
  'var greeting = "hello"',
  'var unused = 42',
  'let count = 10',
  'if (count == "10") {',
  '  console.log(greeting, count)',
  '}',
  'function add(a, b, c) {',
  '  return a + b',
  '}',
  'add(1, 2)',
  '',
].join('\n');

const config = [
  {
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: 'module',
    },
    rules: {
      'no-unused-vars': 'error',
      eqeqeq: ['error', 'always'],
      'prefer-const': 'error',
      'no-var': 'error',
      semi: ['error', 'always'],
    },
  },
];

const messages = linter.verify(code, config, { filename: 'sample.js' });
console.log('=== diagnostics ===');
for (const m of messages) {
  console.log(`${m.line}:${m.column} [${m.severity}] ${m.ruleId}: ${m.message}`);
}
console.log(`total=${messages.length}`);

const fixed = linter.verifyAndFix(code, config, { filename: 'sample.js' });
console.log('=== autofix ===');
console.log(`fixed=${fixed.fixed} remaining=${fixed.messages.length}`);
console.log(fixed.output);
