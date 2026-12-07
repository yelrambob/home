/* MagicMirror² config - server mode
 * Lives at /srv/homelab/magicmirror/config/config.js
 * After editing:  docker compose restart magicmirror
 * Module docs: https://docs.magicmirror.builders/modules/introduction.html
 */
let config = {
  address: "0.0.0.0",   // listen on the network so the TV box can reach it
  port: 8080,
  ipWhitelist: [],      // allow any device on your network to view it

  language: "en",
  locale: "en-US",
  timeFormat: 12,
  units: "imperial",

  modules: [
    {
      module: "clock",
      position: "top_left",
      config: { showWeek: false, dateFormat: "dddd, MMMM D" }
    },
    {
      module: "calendar",
      header: "Calendar",
      position: "top_left",
      config: {
        maximumEntries: 12,
        calendars: [
          {
            // Replace with your own calendar's secret iCal address.
            // Google Calendar: Settings -> your calendar -> "Secret address in iCal format"
            symbol: "calendar-check",
            url: "https://ics.calendarlabs.com/76/mm3137/US_Holidays.ics"
          }
          // Add more calendars here, each in its own { } block
        ]
      }
    },
    {
      module: "weather",
      position: "top_right",
      config: {
        weatherProvider: "openmeteo",   // free, no API key
        type: "current",
        lat: 40.634,
        lon: -74.500
      }
    },
    {
      module: "weather",
      position: "top_right",
      header: "Forecast",
      config: {
        weatherProvider: "openmeteo",
        type: "forecast",
        lat: 40.634,
        lon: -74.500
      }
    }
  ]
};

/*************** DO NOT EDIT THE LINE BELOW ***************/
if (typeof module !== "undefined") { module.exports = config; }
