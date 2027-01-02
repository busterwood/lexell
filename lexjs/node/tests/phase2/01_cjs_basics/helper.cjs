exports.greet = function (who) {
  return 'hello ' + who;
};
exports.wasMain = (require.main === module);
