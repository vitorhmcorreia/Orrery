import { formatChartDay } from '../format.js'

function PopularNote({ date }) {
  // An older list is shown when GitHub had nothing at the last reading.
  const read = date ? `the reading of ${formatChartDay(Date.parse(date))}` : 'the last reading'
  return <p className="note">GitHub’s totals for the 14 days before {read}.</p>
}

export default PopularNote
