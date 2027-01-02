import { createHash } from 'node:crypto';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import prettier from 'prettier';

const outDir = process.argv[2] || '';
if (outDir) mkdirSync(outDir, { recursive: true });

const samples = [
  {
    name: 'sample.js',
    parser: 'babel',
    options: { semi: true, singleQuote: true, trailingComma: 'all', printWidth: 60 },
    code: `function greet(  name,   greeting='Hello' ,extra={a:1,b:2,c:3} ){const msg=greeting+", "+name+"!";return {msg,upper:msg.toUpperCase(),items:[1,2,3,4,5,6].map(x=>x*2).filter(x=>x>4),extra};}\nexport default greet;`,
  },
  {
    name: 'sample.ts',
    parser: 'typescript',
    options: { semi: true, singleQuote: false, printWidth: 60 },
    code: `export interface User<T extends Record<string,unknown>>{id:number;name:string;meta?:T;roles:Array<'admin'|'editor'|'viewer'>}\nexport function formatUser<T extends Record<string,unknown>>(u:User<T>):string{return u.name+" ("+u.roles.join(",")+")";}`,
  },
  {
    name: 'sample.json',
    parser: 'json',
    options: { printWidth: 50 },
    code: `{"name":"lexnode","version":"1.0.0","features":["http","crypto","streams","vm","async_hooks"],"nested":{"a":1,"b":[true,false,null,"hello"]}}`,
  },
  {
    name: 'sample.css',
    parser: 'css',
    options: { singleQuote: true },
    code: `.card,.panel{display:flex;flex-direction:column;gap:12px;padding:1rem 2rem;background:linear-gradient(135deg,#112233,#445566);border-radius:8px}.card:hover{transform:translateY(-2px);box-shadow:0 8px 24px rgba(0,0,0,.2)}`,
  },
  {
    name: 'sample.md',
    parser: 'markdown',
    options: { proseWrap: 'always', printWidth: 60 },
    code: `#   Title Here\n\nThis is a   paragraph with   extra spaces and a very long sentence that should wrap cleanly when Prettier formats the markdown document.\n\n*  item   one\n*  item two\n\n|a|bb|ccc|\n|-|-|-|\n|1|22|333|`,
  },
];

for (const s of samples) {
  const formatted = await prettier.format(s.code, {
    parser: s.parser,
    ...s.options,
  });
  const hash = createHash('sha256').update(formatted).digest('hex');
  if (outDir) writeFileSync(join(outDir, s.name), formatted);
  console.log(`${s.name}: bytes=${Buffer.byteLength(formatted)} sha256=${hash}`);
}
