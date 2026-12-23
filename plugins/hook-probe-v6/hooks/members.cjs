// Prints each member of the JSON object in a file as one line: key, tab, raw JSON value.
const fs = require('fs');
const object = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (object === null || typeof object !== 'object' || Array.isArray(object)) process.exit(1);
const lines = Object.entries(object).map(([key, value]) => `${JSON.stringify(key).slice(1, -1)}\t${JSON.stringify(value)}\n`);
fs.writeFileSync(1, lines.join(''));
