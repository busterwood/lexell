// Upper and lower case of every character, in a string compiled code has just put together.
var L = typeof print === 'function' ? print : console.log; 
var h = 0;
for (var i = 0; i < 65536; i++) { if (i === 0x19b || i === 0x264 || i === 0x1c89 || i === 0x1c8a || (i >= 0xa7c0 && i < 0xa7f5)) continue; var c = String.fromCharCode(i), u = ('a' + c + 'b').toUpperCase(), l = ('A' + c + 'B').toLowerCase(); var o=''; for (var k = 0; k < u.length; k++) o+=u.charCodeAt(k).toString(16)+','; for (k = 0; k < l.length; k++) o += ' '+l.charCodeAt(k).toString(16);  for (k = 0; k < o.length; k++) h = (h * 31 + o.charCodeAt(k)) | 0; if (i % 4096 === 4095) L(i, h); }
