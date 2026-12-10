.pragma library

var SYMBOLS = {
    // Lowercase Greek
    alpha: "α", beta: "β", gamma: "γ", delta: "δ", epsilon: "ϵ", varepsilon: "ε",
    zeta: "ζ", eta: "η", theta: "θ", vartheta: "ϑ", iota: "ι", kappa: "κ",
    lambda: "λ", mu: "μ", nu: "ν", xi: "ξ", pi: "π", varpi: "ϖ",
    rho: "ρ", varrho: "ϱ", sigma: "σ", varsigma: "ς", tau: "τ", upsilon: "υ",
    phi: "ϕ", varphi: "φ", chi: "χ", psi: "ψ", omega: "ω",

    // Uppercase Greek
    Gamma: "Γ", Delta: "Δ", Theta: "Θ", Lambda: "Λ", Xi: "Ξ",
    Pi: "Π", Sigma: "Σ", Upsilon: "Υ", Phi: "Φ", Psi: "Ψ", Omega: "Ω",

    // Calculus, algebra & big operators
    sum: "∑", prod: "∏", coprod: "∐",
    "int": "∫", iint: "∬", iiint: "∭", oint: "∮",
    partial: "∂", nabla: "∇", infty: "∞",
    pm: "±", mp: "∓", times: "×", cdot: "⋅", ast: "∗", star: "⋆", div: "÷",
    oplus: "⊕", ominus: "⊖", otimes: "⊗", odot: "⊙",
    circ: "∘", bullet: "•",

    // Relations
    approx: "≈", neq: "≠", ne: "≠", leq: "≤", le: "≤", geq: "≥", ge: "≥",
    ll: "≪", gg: "≫", equiv: "≡", sim: "∼", simeq: "≃", cong: "≅",
    propto: "∝", mid: "∣", nmid: "∤", parallel: "∥", perp: "⊥",
    langle: "⟨", rangle: "⟩", lceil: "⌈", rceil: "⌉", lfloor: "⌊", rfloor: "⌋",

    // Sets & logic
    subset: "⊂", subseteq: "⊆", nsubset: "⊄", supset: "⊃", supseteq: "⊇",
    "in": "∈", notin: "∉", ni: "∋", cup: "∪", cap: "∩", setminus: "∖",
    emptyset: "∅", varnothing: "∅",
    forall: "∀", exists: "∃", nexists: "∄",
    neg: "¬", lnot: "¬", land: "∧", wedge: "∧", lor: "∨", vee: "∨",
    top: "⊤", bot: "⊥", vdash: "⊢", models: "⊨",

    // Arrows
    to: "→", rightarrow: "→", gets: "←", leftarrow: "←", leftrightarrow: "↔",
    Rightarrow: "⇒", implies: "⇒", Leftarrow: "⇐",
    Leftrightarrow: "⇔", iff: "⇔",
    mapsto: "↦", uparrow: "↑", downarrow: "↓",
    longrightarrow: "⟶", longleftarrow: "⟵", Longrightarrow: "⟹", Longleftrightarrow: "⟺",

    // Misc
    therefore: "∴", because: "∵",
    cdots: "⋯", ldots: "…", vdots: "⋮", ddots: "⋱", dots: "…",
    degree: "°", angle: "∠", triangle: "△",
    dagger: "†", ddagger: "‡", ell: "ℓ", hbar: "ℏ",
    Re: "ℜ", Im: "ℑ", aleph: "ℵ", prime: "′"
};

var UPRIGHT_FUNCS = {
    sin: 1, cos: 1, tan: 1, cot: 1, sec: 1, csc: 1,
    arcsin: 1, arccos: 1, arctan: 1,
    sinh: 1, cosh: 1, tanh: 1, coth: 1,
    log: 1, ln: 1, lg: 1, exp: 1,
    lim: 1, limsup: 1, liminf: 1, sup: 1, inf: 1,
    max: 1, min: 1, arg: 1, det: 1, dim: 1, gcd: 1, deg: 1,
    ker: 1, hom: 1, Pr: 1, mod: 1, bmod: 1
};

var BLACKBOARD = {
    R: "ℝ", N: "ℕ", Z: "ℤ", Q: "ℚ", C: "ℂ", P: "ℙ", E: "𝔼", H: "ℍ", F: "𝔽"
};

var ACCENTS = {
    vec: "\u20D7",
    hat: "\u0302",
    widehat: "\u0302",
    bar: "\u0304",
    overline: "\u0304",
    tilde: "\u0303",
    widetilde: "\u0303",
    dot: "\u0307",
    ddot: "\u0308"
};

function escapeHtml(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function skipWs(str, pos) {
    while (pos < str.length && (str[pos] === " " || str[pos] === "\t" || str[pos] === "\n" || str[pos] === "\r"))
        pos++;
    return pos;
}

// Read either `{...}`, `\cmd`, or a single character as an argument atom.
function readAtom(str, pos) {
    pos = skipWs(str, pos);
    if (pos >= str.length)
        return { text: "", next: pos, braced: false };

    if (str[pos] === "{") {
        var depth = 1;
        var i = pos + 1;
        while (i < str.length && depth > 0) {
            if (str[i] === "\\") {
                i += 2;
                continue;
            }
            if (str[i] === "{") depth++;
            else if (str[i] === "}") depth--;
            i++;
        }
        var end = depth === 0 ? i - 1 : str.length;
        return { text: str.slice(pos + 1, end), next: i, braced: true };
    }

    if (str[pos] === "\\") {
        var m = str.slice(pos).match(/^\\([A-Za-z]+|.)/);
        if (m)
            return { text: m[0], next: pos + m[0].length, braced: false };
    }

    return { text: str[pos], next: pos + 1, braced: false };
}

function needsParens(raw) {
    var t = raw.trim();
    if (t.length <= 1)
        return false;
    if (/^[A-Za-z0-9.]+$/.test(t))
        return false;
    if (/^\\[A-Za-z]+$/.test(t))
        return false;
    if ((t[0] === "(" && t[t.length - 1] === ")") || (t[0] === "[" && t[t.length - 1] === "]"))
        return false;
    return true;
}

function applyAccent(innerHtml, combining) {
    // Strip tags to check if single visible character, or attach combining mark after first base char
    var plain = innerHtml.replace(/<[^>]+>/g, "");
    if (plain.length === 1)
        return innerHtml + combining;
    return "(" + innerHtml + ")" + combining;
}

function formatEnvBody(env, body, isDisplay) {
    var rows = body.trim().split(/\\\\/);
    var formattedRows = [];
    for (var i = 0; i < rows.length; i++) {
        var cells = rows[i].split("&");
        var outCells = [];
        for (var j = 0; j < cells.length; j++) {
            outCells.push(formatMath(cells[j].trim(), false));
        }
        var rowStr = outCells.join("  ").trim();
        if (rowStr.length > 0)
            formattedRows.push(rowStr);
    }
    var sep = isDisplay ? "<br>" : "; ";
    var joined = formattedRows.join(sep);

    if (env === "pmatrix") return "(" + joined + ")";
    if (env === "bmatrix") return "[" + joined + "]";
    if (env === "Bmatrix") return "{" + joined + "}";
    if (env === "vmatrix") return "|" + joined + "|";
    if (env === "Vmatrix") return "‖" + joined + "‖";
    if (env === "cases") return "{ " + joined;
    return joined;
}

function formatMath(expr, isDisplay) {
    if (!expr)
        return "";

    // Expand \begin{env}...\end{env} blocks before general escaping
    var envRe = /\\begin\{([A-Za-z*]+)\}([\s\S]*?)\\end\{\1\}/g;
    if (envRe.test(expr)) {
        envRe.lastIndex = 0;
        var parts = [];
        var last = 0;
        var m;
        while ((m = envRe.exec(expr)) !== null) {
            if (m.index > last)
                parts.push(formatMath(expr.slice(last, m.index), isDisplay));
            parts.push(formatEnvBody(m[1], m[2], isDisplay));
            last = m.index + m[0].length;
        }
        if (last < expr.length)
            parts.push(formatMath(expr.slice(last), isDisplay));
        return parts.join("");
    }

    var out = "";
    var i = 0;
    var len = expr.length;

    while (i < len) {
        var ch = expr[i];

        if (ch === "\\" && i + 1 < len) {
            var nextChar = expr[i + 1];

            // Display line break `\\`
            if (nextChar === "\\") {
                out += isDisplay ? "<br>" : "; ";
                i += 2;
                continue;
            }
            if (nextChar === "," || nextChar === ":" || nextChar === ";" || nextChar === " ") {
                out += " ";
                i += 2;
                continue;
            }
            if (nextChar === "!") {
                i += 2;
                continue;
            }
            if (nextChar === "{" || nextChar === "}" || nextChar === "%" || nextChar === "$" || nextChar === "#") {
                out += nextChar;
                i += 2;
                continue;
            }
            if (nextChar === "&") {
                out += "&amp;";
                i += 2;
                continue;
            }
            if (nextChar === "_") {
                out += "&#95;";
                i += 2;
                continue;
            }
            if (nextChar === "|") {
                out += "‖";
                i += 2;
                continue;
            }

            var cmdMatch = expr.slice(i + 1).match(/^[A-Za-z]+/);
            if (!cmdMatch) {
                out += escapeHtml(nextChar);
                i += 2;
                continue;
            }

            var cmd = cmdMatch[0];
            i += 1 + cmd.length;

            if (cmd === "left" || cmd === "right" || cmd === "big" || cmd === "Big" || cmd === "bigg" || cmd === "Bigg") {
                var p = skipWs(expr, i);
                if (p < len && expr[p] === ".") {
                    i = p + 1;
                } else if (p + 1 < len && expr[p] === "\\" && (expr[p + 1] === "{" || expr[p + 1] === "}")) {
                    out += expr[p + 1];
                    i = p + 2;
                }
                continue;
            }
            if (cmd === "quad") {
                out += "  ";
                continue;
            }
            if (cmd === "qquad") {
                out += "    ";
                continue;
            }
            if (cmd === "frac" || cmd === "dfrac" || cmd === "tfrac") {
                var numAtom = readAtom(expr, i);
                var denAtom = readAtom(expr, numAtom.next);
                i = denAtom.next;
                var numFmt = formatMath(numAtom.text, false);
                var denFmt = formatMath(denAtom.text, false);
                if (needsParens(numAtom.text)) numFmt = "(" + numFmt + ")";
                if (needsParens(denAtom.text)) denFmt = "(" + denFmt + ")";
                var simple = !needsParens(numAtom.text) && !needsParens(denAtom.text);
                out += simple ? (numFmt + "/" + denFmt) : (numFmt + " / " + denFmt);
                continue;
            }
            if (cmd === "binom" || cmd === "tbinom" || cmd === "dbinom") {
                var nAtom = readAtom(expr, i);
                var kAtom = readAtom(expr, nAtom.next);
                i = kAtom.next;
                out += "C(" + formatMath(nAtom.text, false) + ", " + formatMath(kAtom.text, false) + ")";
                continue;
            }
            if (cmd === "sqrt") {
                var pSqrt = skipWs(expr, i);
                var rootIdx = "";
                if (pSqrt < len && expr[pSqrt] === "[") {
                    var closeIdx = expr.indexOf("]", pSqrt + 1);
                    if (closeIdx !== -1) {
                        rootIdx = formatMath(expr.slice(pSqrt + 1, closeIdx), false);
                        i = closeIdx + 1;
                    }
                }
                var radAtom = readAtom(expr, i);
                i = radAtom.next;
                var radFmt = formatMath(radAtom.text, false);
                var prefix = rootIdx !== "" ? ("<sup>" + rootIdx + "</sup>√") : "√";
                out += needsParens(radAtom.text) ? (prefix + "(" + radFmt + ")") : (prefix + radFmt);
                continue;
            }
            if (cmd === "text" || cmd === "textrm" || cmd === "mathrm" || cmd === "operatorname" || cmd === "mbox" || cmd === "mathsf") {
                var txtAtom = readAtom(expr, i);
                i = txtAtom.next;
                out += escapeHtml(txtAtom.text).replace(/\*/g, "&#42;").replace(/_/g, "&#95;");
                continue;
            }
            if (cmd === "mathbf" || cmd === "textbf" || cmd === "boldsymbol" || cmd === "bm") {
                var bfAtom = readAtom(expr, i);
                i = bfAtom.next;
                out += "<b>" + formatMath(bfAtom.text, false) + "</b>";
                continue;
            }
            if (cmd === "mathit") {
                var itAtom = readAtom(expr, i);
                i = itAtom.next;
                out += "<i>" + escapeHtml(itAtom.text) + "</i>";
                continue;
            }
            if (cmd === "mathbb") {
                var bbAtom = readAtom(expr, i);
                i = bbAtom.next;
                var bbOut = "";
                for (var b = 0; b < bbAtom.text.length; b++) {
                    var bc = bbAtom.text[b];
                    bbOut += BLACKBOARD[bc] || escapeHtml(bc);
                }
                out += bbOut;
                continue;
            }
            if (cmd === "pmod") {
                var pmAtom = readAtom(expr, i);
                i = pmAtom.next;
                out += " (mod " + formatMath(pmAtom.text, false) + ")";
                continue;
            }
            if (ACCENTS.hasOwnProperty(cmd)) {
                var accAtom = readAtom(expr, i);
                i = accAtom.next;
                out += applyAccent(formatMath(accAtom.text, false), ACCENTS[cmd]);
                continue;
            }
            if (SYMBOLS.hasOwnProperty(cmd)) {
                out += SYMBOLS[cmd];
                continue;
            }
            if (UPRIGHT_FUNCS.hasOwnProperty(cmd)) {
                out += cmd;
                continue;
            }

            // Unknown command: emit name cleanly without backslash
            out += cmd;
            continue;
        }

        if (ch === "^") {
            var supAtom = readAtom(expr, i + 1);
            i = supAtom.next;
            var supFmt = formatMath(supAtom.text, false);
            if (supFmt !== "")
                out += "<sup>" + supFmt + "</sup>";
            continue;
        }

        if (ch === "_") {
            var subAtom = readAtom(expr, i + 1);
            i = subAtom.next;
            var subFmt = formatMath(subAtom.text, false);
            if (subFmt !== "")
                out += "<sub>" + subFmt + "</sub>";
            continue;
        }

        if (ch === "{" || ch === "}") {
            // Standalone grouping braces inside math
            i++;
            continue;
        }

        if (ch === "*") {
            out += "∗";
            i++;
            continue;
        }

        if (ch === "-") {
            out += "−";
            i++;
            continue;
        }

        if (ch === "<") {
            out += "&lt;";
            i++;
            continue;
        }
        if (ch === ">") {
            out += "&gt;";
            i++;
            continue;
        }
        if (ch === "&") {
            out += "&amp;";
            i++;
            continue;
        }

        // Italicize ASCII letter runs as math variables
        if ((ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z")) {
            var j = i + 1;
            while (j < len && ((expr[j] >= "a" && expr[j] <= "z") || (expr[j] >= "A" && expr[j] <= "Z")))
                j++;
            out += "<i>" + expr.slice(i, j) + "</i>";
            i = j;
            continue;
        }

        if (ch === "\n" || ch === "\r") {
            out += isDisplay ? "<br>" : " ";
            i++;
            continue;
        }

        out += ch;
        i++;
    }

    return out;
}

function splitCodeSegments(input) {
    var segments = [];
    var i = 0;
    var textStart = 0;
    var len = input.length;

    while (i < len) {
        if (input[i] === "`") {
            var tickCount = 0;
            while (i + tickCount < len && input[i + tickCount] === "`")
                tickCount++;

            // Fenced block if >= 3 ticks at line start (ignoring spaces)
            var isFence = false;
            if (tickCount >= 3) {
                var ls = input.lastIndexOf("\n", i - 1) + 1;
                if (/^[ \t]*$/.test(input.slice(ls, i)))
                    isFence = true;
            }

            if (isFence) {
                var closeFence = input.indexOf("\n" + "`".repeat(tickCount), i + tickCount);
                if (closeFence === -1) {
                    // Unclosed fence (still streaming): protect rest of text as code
                    if (i > textStart)
                        segments.push({ code: false, text: input.slice(textStart, i) });
                    segments.push({ code: true, text: input.slice(i) });
                    return segments;
                }
                var lineEnd = input.indexOf("\n", closeFence + 1);
                var endPos = lineEnd === -1 ? len : lineEnd;
                if (i > textStart)
                    segments.push({ code: false, text: input.slice(textStart, i) });
                segments.push({ code: true, text: input.slice(i, endPos) });
                i = endPos;
                textStart = i;
                continue;
            }

            // Inline code span: find matching backtick run
            var needle = "`".repeat(tickCount);
            var closeInline = input.indexOf(needle, i + tickCount);
            while (closeInline !== -1) {
                if ((closeInline + tickCount >= len || input[closeInline + tickCount] !== "`") &&
                    (closeInline === 0 || input[closeInline - 1] !== "`")) {
                    break;
                }
                closeInline = input.indexOf(needle, closeInline + 1);
            }
            if (closeInline !== -1 && input.slice(i, closeInline).indexOf("\n\n") === -1) {
                if (i > textStart)
                    segments.push({ code: false, text: input.slice(textStart, i) });
                var codeEnd = closeInline + tickCount;
                segments.push({ code: true, text: input.slice(i, codeEnd) });
                i = codeEnd;
                textStart = i;
                continue;
            }

            i += tickCount;
            continue;
        }
        i++;
    }

    if (textStart < len)
        segments.push({ code: false, text: input.slice(textStart) });
    return segments;
}

function isLikelyCurrencyOrInvalidInline(inner, closeIdx, str) {
    if (!inner || inner.indexOf("\n\n") !== -1)
        return true;
    // Reject opening `$ ` or closing ` $`
    if (inner[0] === " " || inner[0] === "\t" || inner[0] === "\n")
        return true;
    var last = inner[inner.length - 1];
    if (last === " " || last === "\t" || last === "\n")
        return true;
    // Reject if closing `$` is immediately followed by a digit (e.g. `$5 or $10`)
    if (closeIdx + 1 < str.length && str[closeIdx + 1] >= "0" && str[closeIdx + 1] <= "9")
        return true;
    // Reject prose between two currency amounts like `$5 and $10`
    if (/^\d[\d.,]*\s+[A-Za-z]/.test(inner) && !/[\\^_=<>+\-*\/(){}\[\]|]/.test(inner))
        return true;
    return false;
}

function findUnescapedDollar(str, fromIdx) {
    for (var i = fromIdx; i < str.length; i++) {
        if (str[i] === "$" && (i === 0 || str[i - 1] !== "\\")) {
            if (i + 1 < str.length && str[i + 1] === "$") {
                i++;
                continue;
            }
            return i;
        }
    }
    return -1;
}

function transformPlainText(text) {
    var out = "";
    var i = 0;
    var len = text.length;

    while (i < len) {
        // 1. Display math: $$...$$
        if (text[i] === "$" && i + 1 < len && text[i + 1] === "$" && (i === 0 || text[i - 1] !== "\\")) {
            var closeDD = text.indexOf("$$", i + 2);
            while (closeDD !== -1 && text[closeDD - 1] === "\\")
                closeDD = text.indexOf("$$", closeDD + 2);
            if (closeDD !== -1) {
                var ddBody = formatMath(text.slice(i + 2, closeDD), true).trim();
                out += "\n\n> " + ddBody + "\n\n";
                i = closeDD + 2;
                continue;
            }
        }

        // 2. Display math: \[...\]
        if (text[i] === "\\" && i + 1 < len && text[i + 1] === "[" && (i === 0 || text[i - 1] !== "\\")) {
            var closeBr = text.indexOf("\\]", i + 2);
            if (closeBr !== -1) {
                var brBody = formatMath(text.slice(i + 2, closeBr), true).trim();
                out += "\n\n> " + brBody + "\n\n";
                i = closeBr + 2;
                continue;
            }
        }

        // 3. Inline math: \(...\)
        if (text[i] === "\\" && i + 1 < len && text[i + 1] === "(" && (i === 0 || text[i - 1] !== "\\")) {
            var closePar = text.indexOf("\\)", i + 2);
            if (closePar !== -1 && text.slice(i + 2, closePar).indexOf("\n\n") === -1) {
                out += formatMath(text.slice(i + 2, closePar), false);
                i = closePar + 2;
                continue;
            }
        }

        // 4. Bare \begin{...}...\end{...}
        if (text[i] === "\\" && text.slice(i, i + 7) === "\\begin{") {
            var envM = text.slice(i).match(/^\\begin\{([A-Za-z*]+)\}([\s\S]*?)\\end\{\1\}/);
            if (envM) {
                out += "\n\n> " + formatEnvBody(envM[1], envM[2], true) + "\n\n";
                i += envM[0].length;
                continue;
            }
        }

        // 5. Inline math: $...$
        if (text[i] === "$" && (i === 0 || text[i - 1] !== "\\")) {
            var prev = i > 0 ? text[i - 1] : "";
            var validStart = !/[A-Za-z0-9]/.test(prev);
            if (validStart) {
                var closeD = findUnescapedDollar(text, i + 1);
                if (closeD !== -1) {
                    var inner = text.slice(i + 1, closeD);
                    if (!isLikelyCurrencyOrInvalidInline(inner, closeD, text)) {
                        out += formatMath(inner, false);
                        i = closeD + 1;
                        continue;
                    }
                }
            }
        }

        out += text[i];
        i++;
    }

    return out;
}

function formatMarkdownWithLatex(input) {
    if (!input)
        return "";
    if (input.indexOf("$") === -1 &&
        input.indexOf("\\(") === -1 &&
        input.indexOf("\\[") === -1 &&
        input.indexOf("\\begin{") === -1) {
        return input;
    }

    var segments = splitCodeSegments(input);
    var result = "";
    for (var i = 0; i < segments.length; i++) {
        if (segments[i].code)
            result += segments[i].text;
        else
            result += transformPlainText(segments[i].text);
    }
    return result;
}
