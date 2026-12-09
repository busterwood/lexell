package main

import (
	"bytes"
	"encoding/xml"
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"
	"time"
)

type Node struct {
	Name     xml.Name
	Attrs    []xml.Attr
	Text     string
	Children []*Node
}

func streamCount(data []byte) int {
	dec := xml.NewDecoder(bytes.NewReader(data))
	count := 0
	for {
		tok, err := dec.Token()
		if err == io.EOF {
			break
		}
		if err != nil {
			panic(err)
		}
		if se, ok := tok.(xml.StartElement); ok {
			count += 1 + len(se.Attr)
		}
	}
	return count
}

func parseDom(data []byte) *Node {
	dec := xml.NewDecoder(bytes.NewReader(data))
	root := &Node{}
	stack := []*Node{root}
	for {
		tok, err := dec.Token()
		if err == io.EOF {
			break
		}
		if err != nil {
			panic(err)
		}
		cur := stack[len(stack)-1]
		switch t := tok.(type) {
		case xml.StartElement:
			attrs := make([]xml.Attr, len(t.Attr))
			copy(attrs, t.Attr)
			n := &Node{Name: t.Name, Attrs: attrs}
			cur.Children = append(cur.Children, n)
			stack = append(stack, n)
		case xml.EndElement:
			stack = stack[:len(stack)-1]
		case xml.CharData:
			cur.Children = append(cur.Children, &Node{Text: string(t)})
		}
	}
	return root
}

func queryDom(root *Node) int {
	elems, attrs, textBytes := 0, 0, 0
	var walk func(n *Node)
	walk = func(n *Node) {
		for _, c := range n.Children {
			if c.Name.Local != "" {
				elems++
				attrs += len(c.Attrs)
				walk(c)
			} else {
				textBytes += len(c.Text)
			}
		}
	}
	walk(root)
	return elems*1000 + attrs + (textBytes & 1023)
}

func writeDom(root *Node) int {
	var buf bytes.Buffer
	enc := xml.NewEncoder(&buf)
	var walk func(n *Node)
	walk = func(n *Node) {
		if n.Name.Local != "" {
			_ = enc.EncodeToken(xml.StartElement{Name: n.Name, Attr: n.Attrs})
			for _, c := range n.Children {
				walk(c)
			}
			_ = enc.EncodeToken(xml.EndElement{Name: n.Name})
		} else if n.Text != "" {
			_ = enc.EncodeToken(xml.CharData(n.Text))
		}
	}
	for _, c := range root.Children {
		walk(c)
	}
	_ = enc.Flush()
	return buf.Len()
}

func ms(d time.Duration) string {
	ns := d.Nanoseconds()
	return fmt.Sprintf("%d.%03d", ns/1_000_000, (ns/1_000)%1_000)
}

func main() {
	data, err := os.ReadFile(os.Args[1])
	if err != nil {
		panic(err)
	}
	reps := 5
	if len(os.Args) > 2 {
		reps, _ = strconv.Atoi(os.Args[2])
	}
	mode := "all"
	if len(os.Args) > 3 {
		mode = os.Args[3]
	}
	// Go encoding/xml skips whitespace text outside root cleanly, keep same metric check
	_ = strings.Builder{}

	var check int
	var best time.Duration
	if mode == "all" || mode == "stream" {
		for r := 0; r < reps; r++ {
			t0 := time.Now()
			check = streamCount(data)
			dt := time.Since(t0)
			if r == 0 || dt < best {
				best = dt
			}
		}
		fmt.Printf("stream %d %s\n", check, ms(best))
		if mode == "stream" {
			return
		}
	}

	var root *Node
	for r := 0; r < reps; r++ {
		t0 := time.Now()
		root = parseDom(data)
		dt := time.Since(t0)
		if r == 0 || dt < best {
			best = dt
		}
	}
	fmt.Printf("dom %d %s\n", len(root.Children), ms(best))
	if mode == "dom" {
		return
	}

	for r := 0; r < reps; r++ {
		t0 := time.Now()
		check = queryDom(root)
		dt := time.Since(t0)
		if r == 0 || dt < best {
			best = dt
		}
	}
	fmt.Printf("query %d %s\n", check, ms(best))

	for r := 0; r < reps; r++ {
		t0 := time.Now()
		check = writeDom(root)
		dt := time.Since(t0)
		if r == 0 || dt < best {
			best = dt
		}
	}
	fmt.Printf("write %d %s\n", check, ms(best))
}
