// Pipit renderer for the JavaScript for Automation runtime included with macOS.
// Only this fixed code runs. Widget data and remote values never become source.
ObjC.import('Foundation')

function command(path, args) {
    const task = $.NSTask.alloc.init
    task.launchPath = path
    task.arguments = args
    const pipe = $.NSPipe.pipe
    task.standardOutput = pipe
    task.standardError = $.NSFileHandle.fileHandleWithNullDevice
    task.launch
    const output = pipe.fileHandleForReading.readDataToEndOfFile
    task.waitUntilExit
    if (task.terminationStatus !== 0) throw Error('unavailable')
    return ObjC.unwrap($.NSString.alloc.initWithDataEncoding(output, $.NSUTF8StringEncoding))
}

function clean(value, limit) {
    // Never let input create a second row, a submenu or a host action.
    const line = String(value).replace(/[|\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]/g, ' ')
        .trim().replace(/^--+/, '—')
    return Array.from(line).slice(0, limit).join('') || '—'
}

function render(widget) {
    const now = new Date()
    const day = 86400000
    const y = now.getFullYear(), m = now.getMonth(), d = now.getDate()
    const today = Date.UTC(y, m, d)
    const index = (today - Date.UTC(y, 0, 1)) / day
    const yearLength = (Date.UTC(y + 1, 0, 1) - Date.UTC(y, 0, 1)) / day
    const hours = now.getHours() + now.getMinutes() / 60
    const year = (index + hours / 24) / yearLength
    const work = Math.min(1, Math.max(0, (hours - 9) / 8))
    const lunation = ((now.getTime() - Date.UTC(2000, 0, 6, 18, 14)) / day / 29.530588853 % 1 + 1) % 1
    const phase = Math.round(lunation * 8) % 8
    let power, json
    if (widget.source) {
        const body = command('/usr/bin/curl', ['-q', '--silent', '--fail', '--globoff', '--proto', '=https',
            '--max-time', '8', '--max-filesize', '262144', '--url', widget.source])
        if (!body || body.length > 262144) throw Error('data')
        json = JSON.parse(body)
    }

    function bar(fraction) {
        const n = Math.round(8 * fraction)
        return '▰'.repeat(n) + '▱'.repeat(8 - n)
    }

    function field(_, key, arg) {
        switch (key) {
        case 'time':
        case 'time12':
        case 'date':
        case 'weekday': {
            const options = {timeZone: arg}
            if (key === 'date') Object.assign(options, {month:'short', day:'numeric', year:'numeric'})
            else if (key === 'weekday') options.weekday = 'long'
            else Object.assign(options, {hour:'2-digit', minute:'2-digit', hourCycle:key === 'time12' ? 'h12' : 'h23'})
            return new Intl.DateTimeFormat(key === 'time12' ? 'en-US' : 'en-GB', options).format(now)
        }
        case 'days': case 'since': {
            const diff = (Date.parse(arg + 'T00:00:00Z') - today) / day
            return key === 'since' ? -diff : Math.max(0, diff)
        }
        case 'week': {
            const thursday = new Date(today + (4 - (now.getDay() || 7)) * day)
            return Math.ceil(((thursday - Date.UTC(thursday.getUTCFullYear(), 0, 1)) / day + 1) / 7)
        }
        case 'yearDay': return index + 1
        case 'daysLeft': return yearLength - index - 1
        case 'day': return Math.floor(hours / 24 * 100) + '%'
        case 'dayBar': return bar(hours / 24)
        case 'month': return Math.floor((d - 1 + hours / 24) / new Date(y, m + 1, 0).getDate() * 100) + '%'
        case 'year': return Math.floor(year * 100) + '%'
        case 'yearBar': return bar(year)
        case 'workday': return Math.floor(work * 100) + '%'
        case 'workBar': return bar(work)
        case 'moon': return ['●','☽','◐','◕','○','◕','◑','☾'][phase]
        case 'phase': return ['New moon','Waxing crescent','First quarter','Waxing gibbous','Full moon','Waning gibbous','Last quarter','Waning crescent'][phase]
        case 'illumination': return Math.round((1 - Math.cos(lunation * 2 * Math.PI)) * 50) + '%'
        case 'battery':
        case 'power':
            if (!power) power = command('/usr/bin/pmset', ['-g', 'batt'])
            if (key === 'battery') return (power.match(/\d+%/) || ['AC'])[0]
            return /AC Power/.test(power) ? 'Plugged in' : 'On battery'
        case 'free': {
            const volume = command('/bin/df', ['-k', '/System/Volumes/Data'])
            return Math.round(Number(volume.trim().split('\n')[1].split(/\s+/)[3]) * 1024 / 1e9) + ' GB'
        }
        case 'uptime': {
            const minutes = Math.floor($.NSProcessInfo.processInfo.systemUptime / 60)
            const days = Math.floor(minutes / 1440)
            return (days ? days + 'd ' : '') + Math.floor(minutes / 60) % 24 + 'h ' + minutes % 60 + 'm'
        }
        case 'json':
        case 'round': {
            let value = json
            for (const part of arg.split('.')) {
                if (value == null || !Object.prototype.hasOwnProperty.call(value, part)) throw Error('field')
                value = value[part]
            }
            if (!['string','number','boolean'].includes(typeof value)) throw Error('type')
            if (key === 'round') {
                if (!Number.isFinite(Number(value))) throw Error('number')
                return Math.round(Number(value))
            }
            return value
        }
        default: throw Error('field')
        }
    }
    const format = (line, limit) => clean(line.replace(/\{(\w+)(?::([^{}]+))?\}/g, field), limit)
    const rows = [format(widget.title, 40), '---'].concat(widget.menu.map(row => format(row, 120)))
    if (widget.link) rows.push('Open ' + widget.link.split('/')[2].split('?')[0] + ' | href=' + widget.link)
    rows.push('Refresh | refresh=true')
    return rows.join('\n')
}

function run() {
    const bytes = $.NSData.alloc.initWithBase64EncodedStringOptions(pipitData, 0)
    const widget = JSON.parse(ObjC.unwrap($.NSString.alloc.initWithDataEncoding(bytes, $.NSUTF8StringEncoding)))
    try {
        return render(widget)
    } catch (_) {
        return clean(widget.name, 22) + ' —\n---\n' + (widget.source ? 'Couldn’t read the web data.' : 'Couldn’t read this Mac.') + '\nRefresh | refresh=true'
    }
}
