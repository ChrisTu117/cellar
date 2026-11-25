package formula

import (
	"errors"
	"strconv"
	"strings"
)

const (
	// MaxSource is the longest cell content, in bytes.
	MaxSource = 256
	maxDepth  = 24 // nesting of parentheses, calls and signs
)

// Node kinds. Operators use their own character.
const (
	nodeNum   = 'n'
	nodeText  = 't'
	nodeBool  = 'b'
	nodeErr   = 'e'
	nodeRef   = 'r'
	nodeRange = 'R'
	nodeCall  = 'c'
	nodeNeg   = '~'
	nodePct   = '%'
	nodeLE    = 'l' // <=
	nodeGE    = 'g' // >=
	nodeNE    = '!' // <>
)

// node is a parsed expression.
type node struct {
	kind byte
	val  Value  // constants
	name string // function name
	rng  Range  // references
	args []*node
}

// Formula is a parsed formula.
type Formula struct {
	root *node
}

// IsFormula reports whether cell content is a formula rather than data.
func IsFormula(src string) bool { return len(src) > 0 && src[0] == '=' }

// Parse parses a formula, including its leading "=".
func Parse(src string) (*Formula, error) {
	if !IsFormula(src) {
		return nil, errors.New("a formula starts with =")
	}
	if len(src) > MaxSource {
		return nil, errors.New("a formula is at most " + strconv.Itoa(MaxSource) + " bytes")
	}
	p := &parser{src: src, pos: 1}
	p.next()
	n := p.expr(0)
	if p.err == nil && p.tok.kind != tokEnd {
		p.fail("unexpected " + p.tok.text(src))
	}
	if p.err != nil {
		return nil, p.err
	}
	return &Formula{n}, nil
}

// Refs returns the cells and ranges the formula mentions, in order.
func (f *Formula) Refs() []Range {
	var out []Range
	collectRefs(f.root, &out)
	return out
}

func collectRefs(n *node, out *[]Range) {
	if n.kind == nodeRef || n.kind == nodeRange {
		*out = append(*out, n.rng)
	}
	for _, a := range n.args {
		collectRefs(a, out)
	}
}

// Shift rewrites a formula copied dcol columns right and drow rows down: the
// parts of each reference without a "$" move along. It fails if a reference
// would leave the sheet. Data is returned unchanged.
func Shift(src string, dcol, drow int) (string, error) {
	if !IsFormula(src) {
		return src, nil
	}
	if _, err := Parse(src); err != nil {
		return "", err
	}
	p := &parser{src: src, pos: 1}
	out, last := "", 0
	for p.next(); p.tok.kind != tokEnd; p.next() {
		if p.tok.kind != tokRef {
			continue
		}
		r := p.tok.ref
		if !r.AbsCol {
			r.Col += dcol
		}
		if !r.AbsRow {
			r.Row += drow
		}
		if r.Col < 1 || r.Col > MaxCols || r.Row < 1 || r.Row > MaxRows {
			return "", errors.New("the copy would refer to a cell outside the sheet")
		}
		out += src[last:p.tok.start] + r.String()
		last = p.tok.end
	}
	out += src[last:]
	if len(out) > MaxSource {
		return "", errors.New("the copied formula is too long")
	}
	return out, nil
}

// Tokens.
const (
	tokEnd = iota
	tokNum
	tokText
	tokName
	tokRef
	tokOp
	tokErr
)

type token struct {
	kind       int
	start, end int
	op         byte // tokOp
	num        Num
	str        string // tokText, tokName (upper case), tokErr
	ref        Ref
}

func (t token) text(src string) string {
	if t.kind == tokEnd {
		return "end of formula"
	}
	return strconv.Quote(src[t.start:t.end])
}

type parser struct {
	src   string
	pos   int
	tok   token
	depth int
	err   error
}

func (p *parser) fail(msg string) {
	if p.err == nil {
		p.err = errors.New("at character " + strconv.Itoa(p.tok.start+1) + ": " + msg)
	}
	p.tok = token{kind: tokEnd, start: len(p.src), end: len(p.src)}
	p.pos = len(p.src)
}

// next scans one token into p.tok.
func (p *parser) next() {
	src := p.src
	for p.pos < len(src) && (src[p.pos] == ' ' || src[p.pos] == '\t' || src[p.pos] == '\n' || src[p.pos] == '\r') {
		p.pos++
	}
	start := p.pos
	p.tok = token{kind: tokEnd, start: start, end: start}
	if start == len(src) {
		return
	}
	c := src[start]
	switch {
	case c >= '0' && c <= '9' || c == '.':
		i := start
		for i < len(src) && (src[i] >= '0' && src[i] <= '9' || src[i] == '.') {
			i++
		}
		n, ok := ParseNum(src[start:i])
		if !ok {
			p.fail("bad number " + src[start:i])
			return
		}
		p.emit(token{kind: tokNum, num: n}, i)
	case c == '"':
		s := ""
		i := start + 1
		from := i
		for {
			if i >= len(src) {
				p.fail("text is missing its closing quote")
				return
			}
			if src[i] == '"' {
				s += src[from:i]
				if i+1 < len(src) && src[i+1] == '"' { // "" is a quote
					s += "\""
					i += 2
					from = i
					continue
				}
				break
			}
			i++
		}
		p.emit(token{kind: tokText, str: s}, i+1)
	case c == '#':
		for _, code := range []string{ErrDiv, ErrValue, ErrRef, ErrName, ErrNum, ErrNA, ErrCycle, ErrLimit} {
			if strings.HasPrefix(src[start:], code) {
				p.emit(token{kind: tokErr, str: code}, start+len(code))
				return
			}
		}
		p.fail("unknown error value")
	case c == '$' || isWord(c):
		if r, n := scanRef(src[start:]); n > 0 {
			end := start + n
			if end == len(src) || src[end] != '!' {
				p.emit(token{kind: tokRef, ref: r}, end)
				return
			}
		}
		i := start
		for i < len(src) && isWord(src[i]) {
			i++
		}
		if i == start {
			p.fail("bad reference")
			return
		}
		word := src[start:i]
		if i < len(src) && src[i] == '!' { // sheet!A1
			r, n := scanRef(src[i+1:])
			if n == 0 {
				p.fail("expected a cell after " + word + "!")
				return
			}
			r.Sheet = strings.ToLower(word)
			p.emit(token{kind: tokRef, ref: r}, i+1+n)
			return
		}
		p.emit(token{kind: tokName, str: strings.ToUpper(word)}, i)
	case c == '<' && strings.HasPrefix(src[start:], "<="):
		p.emit(token{kind: tokOp, op: nodeLE}, start+2)
	case c == '<' && strings.HasPrefix(src[start:], "<>"):
		p.emit(token{kind: tokOp, op: nodeNE}, start+2)
	case c == '>' && strings.HasPrefix(src[start:], ">="):
		p.emit(token{kind: tokOp, op: nodeGE}, start+2)
	case strings.IndexByte("+-*/^&=<>%(),:", c) >= 0:
		p.emit(token{kind: tokOp, op: c}, start+1)
	default:
		p.tok.end = start + 1
		p.fail("unexpected character")
	}
}

func (p *parser) emit(t token, end int) {
	t.start, t.end = p.pos, end
	p.tok, p.pos = t, end
}

// Binding power of each binary operator, as in other spreadsheets. All of
// them associate to the left.
func power(t token) int {
	if t.kind != tokOp {
		return 0
	}
	switch t.op {
	case '=', '<', '>', nodeLE, nodeGE, nodeNE:
		return 1
	case '&':
		return 2
	case '+', '-':
		return 3
	case '*', '/':
		return 4
	case '^':
		return 5
	}
	return 0
}

// expr parses operators that bind tighter than min.
func (p *parser) expr(min int) *node {
	p.depth++
	defer p.leave()
	if p.depth > maxDepth {
		p.fail("too deeply nested")
		return nil
	}
	left := p.unary()
	for p.err == nil {
		bp := power(p.tok)
		if bp <= min {
			break
		}
		op := p.tok.op
		p.next()
		right := p.expr(bp)
		left = &node{kind: op, args: []*node{left, right}}
	}
	return left
}

func (p *parser) leave() { p.depth-- }

// unary parses signs and "%". A sign binds tighter than "^", so -2^2 is 4.
func (p *parser) unary() *node {
	if p.tok.kind == tokOp && (p.tok.op == '-' || p.tok.op == '+') {
		neg := p.tok.op == '-'
		p.depth++
		defer p.leave()
		if p.depth > maxDepth {
			p.fail("too deeply nested")
			return nil
		}
		p.next()
		n := p.unary()
		if neg && p.err == nil {
			n = &node{kind: nodeNeg, args: []*node{n}}
		}
		return n
	}
	n := p.primary()
	for p.err == nil && p.tok.kind == tokOp && p.tok.op == '%' {
		p.next()
		n = &node{kind: nodePct, args: []*node{n}}
	}
	return n
}

func (p *parser) primary() *node {
	t := p.tok
	switch t.kind {
	case tokNum:
		p.next()
		return &node{kind: nodeNum, val: NewNumber(t.num)}
	case tokText:
		p.next()
		return &node{kind: nodeText, val: NewText(t.str)}
	case tokErr:
		p.next()
		return &node{kind: nodeErr, val: NewError(t.str)}
	case tokRef:
		p.next()
		return p.reference(t.ref)
	case tokName:
		p.next()
		if p.tok.kind == tokOp && p.tok.op == '(' {
			return p.call(t)
		}
		switch t.str {
		case "TRUE", "FALSE":
			return &node{kind: nodeBool, val: NewBool(t.str == "TRUE")}
		}
		p.tok = t
		p.fail("unknown name " + t.text(p.src) + " (cells run from A1 to Z" + strconv.Itoa(MaxRows) + ")")
		return nil
	case tokOp:
		if t.op == '(' {
			p.next()
			n := p.expr(0)
			p.expect(')')
			return n
		}
	}
	p.fail("expected a value, found " + t.text(p.src))
	return nil
}

func (p *parser) reference(a Ref) *node {
	if p.tok.kind != tokOp || p.tok.op != ':' {
		return &node{kind: nodeRef, rng: Range{a, a}}
	}
	p.next()
	if p.tok.kind != tokRef {
		p.fail("expected a cell after :")
		return nil
	}
	b := p.tok.ref
	if b.Sheet != "" && b.Sheet != a.Sheet {
		p.fail("a range must stay on one sheet")
		return nil
	}
	b.Sheet = ""
	p.next()
	r := Range{a, b}.ordered()
	return &node{kind: nodeRange, rng: r}
}

func (p *parser) call(name token) *node {
	n := &node{kind: nodeCall, name: name.str}
	lo, hi, ok := arity(name.str)
	if !ok {
		p.tok = name
		p.fail("unknown function " + name.str)
		return nil
	}
	p.next() // the parenthesis
	if p.tok.kind == tokOp && p.tok.op == ')' {
		p.next()
	} else {
		for p.err == nil {
			n.args = append(n.args, p.expr(0))
			if p.tok.kind == tokOp && p.tok.op == ',' {
				p.next()
				continue
			}
			p.expect(')')
			break
		}
	}
	if p.err == nil && (len(n.args) < lo || len(n.args) > hi) {
		p.tok = name
		p.fail(name.str + " takes " + countText(lo, hi))
	}
	return n
}

func countText(lo, hi int) string {
	s := strconv.Itoa(lo)
	if hi >= manyArgs {
		return s + " or more arguments"
	}
	if hi != lo {
		s += " to " + strconv.Itoa(hi)
	}
	if s == "1" {
		return "1 argument"
	}
	return s + " arguments"
}

func (p *parser) expect(op byte) {
	if p.err != nil {
		return
	}
	if p.tok.kind != tokOp || p.tok.op != op {
		p.fail("expected " + string(rune(op)) + ", found " + p.tok.text(p.src))
		return
	}
	p.next()
}
