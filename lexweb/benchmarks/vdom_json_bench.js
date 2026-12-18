// vdom_json_bench.js — Realistic browser/framework workload suite for LexJS evaluation:
//   1. VDOM Create + Diff + Patch (1,000-node tree, 50 iterations, polymorphic props)
//   2. Hand-written Recursive-Descent JSON Parser (~16 KB nested payload, 80 iterations)
//   3. Branchy Polymorphic AST Evaluator (with cold error paths, 200 iterations)
// Runs identically under lexjs, quickjs, node/v8-jitless, and v8-jit.

(function () {
  var nowMs = (typeof __nowMs === "function")
    ? __nowMs
    : (typeof performance !== "undefined" && typeof performance.now === "function")
      ? function () { return performance.now(); }
      : function () { return Date.now(); };
  var emit = (typeof print === "function") ? print : console.log;

  // ============================================================================
  // 1. 1,000-Node Virtual DOM Create + Diff + Patch
  // ============================================================================
  function createElement(tag, props, children) {
    return { tag: tag, props: props, children: children };
  }

  function buildVdomTree(tick) {
    // 100 sections * (1 section + 1 header + 1 title + 1 badge + 3 items * (1 item + 1 label)) = 1,000+ nodes
    var sections = new Array(100);
    for (var s = 0; s < 100; s++) {
      var active = ((s + tick) & 3) === 0;
      var items = new Array(3);
      for (var j = 0; j < 3; j++) {
        var idx = s * 3 + j;
        var itemProps = ((idx + tick) & 1) === 0
          ? { id: idx, cls: active ? "row on" : "row", count: idx + tick }
          : { id: idx, cls: "row alt", count: idx + tick, flag: active };
        var lbl = createElement("span", { cls: "lbl", text: "item-" + idx }, null);
        items[j] = createElement("li", itemProps, [lbl]);
      }
      var title = createElement("h3", { cls: "ttl", text: "Section " + s }, null);
      var badge = createElement("b", { cls: active ? "b-on" : "b-off", val: (s + tick) & 15 }, null);
      var hdr = createElement("div", { cls: "hdr", idx: s }, [title, badge]);
      sections[s] = createElement("section", { id: s, cls: active ? "sec act" : "sec" }, [hdr, items[0], items[1], items[2]]);
    }
    return createElement("main", { cls: "app", tick: tick }, sections);
  }

  function diffProps(oldP, newP, nodeId, patches) {
    if (oldP === newP) return;
    if (oldP.cls !== newP.cls) patches.push({ op: 1, id: nodeId, k: "cls", v: newP.cls });
    if (oldP.count !== newP.count) patches.push({ op: 1, id: nodeId, k: "count", v: newP.count });
    if (oldP.val !== newP.val) patches.push({ op: 1, id: nodeId, k: "val", v: newP.val });
    if (oldP.flag !== newP.flag) patches.push({ op: 1, id: nodeId, k: "flag", v: newP.flag });
    if (oldP.text !== newP.text) patches.push({ op: 1, id: nodeId, k: "text", v: newP.text });
  }

  var nextDiffId = 0;
  function diffNode(oldN, newN, patches) {
    var id = nextDiffId++;
    if (oldN === null) {
      patches.push({ op: 2, id: id, node: newN });
      return;
    }
    if (newN === null) {
      patches.push({ op: 3, id: id });
      return;
    }
    if (oldN.tag !== newN.tag) {
      patches.push({ op: 4, id: id, node: newN });
      return;
    }
    diffProps(oldN.props, newN.props, id, patches);
    var oc = oldN.children;
    var nc = newN.children;
    if (oc === null && nc === null) return;
    var ol = oc ? oc.length : 0;
    var nl = nc ? nc.length : 0;
    var maxL = ol > nl ? ol : nl;
    for (var i = 0; i < maxL; i++) {
      diffNode(i < ol ? oc[i] : null, i < nl ? nc[i] : null, patches);
    }
  }

  function applyPatches(domState, patches) {
    var applied = 0;
    for (var i = 0; i < patches.length; i++) {
      var p = patches[i];
      if (p.op === 1) {
        var cur = domState[p.id];
        if (!cur) { cur = {}; domState[p.id] = cur; }
        cur[p.k] = p.v;
        applied++;
      } else if (p.op === 2 || p.op === 4) {
        domState[p.id] = p.node.props;
        applied++;
      } else {
        domState[p.id] = null;
        applied++;
      }
    }
    return applied;
  }

  function runVdomBench(iters) {
    var domState = new Array(1200);
    var prev = buildVdomTree(0);
    var totalPatches = 0;
    var totalNodes = 0;
    for (var t = 1; t <= iters; t++) {
      var next = buildVdomTree(t);
      var patches = [];
      nextDiffId = 0;
      diffNode(prev, next, patches);
      totalNodes += nextDiffId;
      totalPatches += applyPatches(domState, patches);
      prev = next;
    }
    if (totalNodes !== iters * 1001 || totalPatches !== 55000) {
      throw new Error("VDOM checksum mismatch: nodes=" + totalNodes + " patches=" + totalPatches);
    }
    return totalPatches;
  }

  // ============================================================================
  // 2. Recursive-Descent JSON Parser
  // ============================================================================
  function buildSampleJson() {
    var parts = ['{"meta":{"version":2,"ok":true,"empty":null,"ratio":0.625},"users":['];
    for (var i = 0; i < 120; i++) {
      if (i > 0) parts.push(",");
      parts.push('{"id":' + i + ',"name":"user_' + i + '","score":' + ((i * 17) % 1000) +
        ',"active":' + ((i & 1) === 0 ? "true" : "false") +
        ',"tags":["alpha","beta_' + (i & 7) + '","gamma"],"pos":{"x":' + (i * 1.5) + ',"y":' + (-i * 0.25) + '}}');
    }
    parts.push("]}");
    return parts.join("");
  }

  var jSrc = "";
  var jPos = 0;
  var jLen = 0;

  function skipWs() {
    while (jPos < jLen) {
      var c = jSrc.charCodeAt(jPos);
      if (c === 32 || c === 9 || c === 10 || c === 13) jPos++;
      else break;
    }
  }

  function parseJsonString() {
    jPos++; // skip '"'
    var start = jPos;
    var hasEsc = false;
    while (jPos < jLen) {
      var c = jSrc.charCodeAt(jPos);
      if (c === 34) {
        var s = jSrc.slice(start, jPos);
        jPos++;
        return hasEsc ? s : s;
      }
      if (c === 92) { hasEsc = true; jPos += 2; continue; }
      jPos++;
    }
    throw new Error("Unterminated string");
  }

  function parseJsonNumber() {
    var neg = false;
    if (jSrc.charCodeAt(jPos) === 45) { neg = true; jPos++; }
    var val = 0;
    while (jPos < jLen) {
      var d = jSrc.charCodeAt(jPos) - 48;
      if (d < 0 || d > 9) break;
      val = val * 10 + d;
      jPos++;
    }
    if (jPos < jLen && jSrc.charCodeAt(jPos) === 46) {
      jPos++;
      var scale = 0.1;
      while (jPos < jLen) {
        var fd = jSrc.charCodeAt(jPos) - 48;
        if (fd < 0 || fd > 9) break;
        val += fd * scale;
        scale *= 0.1;
        jPos++;
      }
    }
    return neg ? -val : val;
  }

  function parseJsonArray() {
    jPos++; // skip '['
    skipWs();
    var arr = [];
    if (jSrc.charCodeAt(jPos) === 93) { jPos++; return arr; }
    while (jPos < jLen) {
      arr.push(parseJsonValue());
      skipWs();
      var c = jSrc.charCodeAt(jPos);
      if (c === 44) { jPos++; skipWs(); continue; }
      if (c === 93) { jPos++; return arr; }
      throw new Error("Expected , or ] at " + jPos);
    }
    throw new Error("Unterminated array");
  }

  function parseJsonObject() {
    jPos++; // skip '{'
    skipWs();
    var obj = {};
    if (jSrc.charCodeAt(jPos) === 125) { jPos++; return obj; }
    while (jPos < jLen) {
      var k = parseJsonString();
      skipWs();
      if (jSrc.charCodeAt(jPos) !== 58) throw new Error("Expected : at " + jPos);
      jPos++;
      skipWs();
      obj[k] = parseJsonValue();
      skipWs();
      var c = jSrc.charCodeAt(jPos);
      if (c === 44) { jPos++; skipWs(); continue; }
      if (c === 125) { jPos++; return obj; }
      throw new Error("Expected , or } at " + jPos);
    }
    throw new Error("Unterminated object");
  }

  function parseJsonValue() {
    skipWs();
    var c = jSrc.charCodeAt(jPos);
    if (c === 123) return parseJsonObject();
    if (c === 91) return parseJsonArray();
    if (c === 34) return parseJsonString();
    if (c === 116) { jPos += 4; return true; }
    if (c === 102) { jPos += 5; return false; }
    if (c === 110) { jPos += 4; return null; }
    return parseJsonNumber();
  }

  function runJsonBench(iters) {
    var payload = buildSampleJson();
    var sum = 0;
    for (var i = 0; i < iters; i++) {
      jSrc = payload;
      jPos = 0;
      jLen = payload.length;
      var parsed = parseJsonValue();
      var users = parsed.users;
      for (var u = 0; u < users.length; u++) {
        sum += users[u].score + users[u].pos.x;
      }
    }
    if (Math.round(sum) !== 5527200) {
      throw new Error("JSON checksum mismatch: " + sum);
    }
    return sum;
  }

  // ============================================================================
  // 3. Branchy Polymorphic AST Evaluator (with Cold Error Paths)
  // ============================================================================
  function LitNode(v) { this.v = v; this.kind = 0; }
  LitNode.prototype.eval = function (env) {
    if (this.kind < 0) throw new Error("bad lit");
    return this.v;
  };
  function VarNode(k) { this.v = k; this.kind = 1; }
  VarNode.prototype.eval = function (env) {
    if (this.kind < 0) throw new Error("bad var");
    return env[this.v];
  };
  function AddNode(a, b) { this.a = a; this.b = b; this.kind = 2; }
  AddNode.prototype.eval = function (env) {
    if (this.kind < 0) throw new Error("bad add");
    var x = this.a.eval(env);
    var y = this.b.eval(env);
    if (x > 1000000) return x - y;
    return x + y;
  };
  function MulNode(a, b) { this.a = a; this.b = b; this.kind = 3; }
  MulNode.prototype.eval = function (env) {
    if (this.kind < 0) throw new Error("bad mul");
    var x = this.a.eval(env);
    var y = this.b.eval(env);
    return (x * y) | 0;
  };

  function buildExprTree(depth) {
    if (depth <= 0) {
      return new LitNode(3);
    }
    if (depth === 1) {
      return new AddNode(new VarNode(0), new VarNode(1));
    }
    var l = buildExprTree(depth - 1);
    var r = buildExprTree(depth - 2);
    return (depth & 1) === 0 ? new AddNode(l, r) : new MulNode(l, r);
  }

  function runAstBench(iters) {
    var root = buildExprTree(11);
    var env = [2, 5];
    var acc = 0;
    for (var i = 0; i < iters; i++) {
      env[0] = (i & 7) + 1;
      env[1] = ((i >> 1) & 7) + 2;
      acc = (acc + root.eval(env)) | 0;
    }
    if (acc !== 312074320) {
      throw new Error("AST checksum mismatch: " + acc);
    }
    return acc;
  }

  // Run & report
  var t0 = nowMs();
  var vdomOut = runVdomBench(50);
  var t1 = nowMs();
  var jsonOut = runJsonBench(80);
  var t2 = nowMs();
  var astOut = runAstBench(200);
  var t3 = nowMs();

  var dVdom = (t1 - t0);
  var dJson = (t2 - t1);
  var dAst = (t3 - t2);
  var dTot = (t3 - t0);
  emit("vdom_diff_50x:   " + dVdom.toFixed(2) + " ms (patches=" + vdomOut + ")");
  emit("json_parse_80x:  " + dJson.toFixed(2) + " ms (sum=" + Math.round(jsonOut) + ")");
  emit("poly_ast_200x:   " + dAst.toFixed(2) + " ms (acc=" + astOut + ")");
  emit("TOTAL:           " + dTot.toFixed(2) + " ms");
})();
