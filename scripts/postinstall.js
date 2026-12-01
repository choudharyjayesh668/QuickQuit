'use strict';

// Only a global npm install on macOS triggers automatic app setup.
process.exitCode = require('../lib/quickquit.js').postinstall();
