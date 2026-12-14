// Talks to e2e/fake_supabase.js.
//   SET      settings to change, e.g. "offline=true"
//   EXPECT   titles of all the stored seeds, separated by commas
var url = 'http://localhost:54399/ctl'

function read(query) {
  return json(http.get(url + (query ? '?' + query : '')).body)
}

if (typeof SET !== 'undefined' && SET) read(SET)

if (typeof EXPECT !== 'undefined') {
  var found
  // The app stores in the background: give it a few seconds
  for (var i = 0; i < 200; i++) {
    found = read().docs.map(function (d) { return d.title }).join(',')
    if (found === EXPECT) break
  }
  if (found !== EXPECT) throw new Error('Stored seeds: "' + found + '", expected "' + EXPECT + '"')
}
