.pragma library

// There is a copy of the widget on every monitor's bar. This file is shared by
// all of them, so only the first copy takes readings and hands them to the rest.
var members = []

function join(widget) { members.push(widget); elect() }

function leave(widget) {
  members = members.filter(function(m) { return m !== widget })
  elect()
}

function elect() { members.forEach(function(m, i) { m.leading = i === 0 }) }

function publish(machine, line) { members.forEach(function(m) { m.receive(machine, line) }) }
