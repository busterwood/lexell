const received = [];
process.on('message', (msg) => {
  received.push(msg);
  if (msg.cmd === 'echo') {
    process.send({ reply: msg.value * 2, tag: 'ok' });
  } else if (msg.cmd === 'done') {
    process.send({ summary: received.length });
    process.disconnect();
  }
});
