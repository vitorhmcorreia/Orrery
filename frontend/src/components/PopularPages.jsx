import { formatNumber } from '../format.js'
import ExternalLink from './ExternalLink.jsx'
import PopularNote from './PopularNote.jsx'

function PopularPages({ items, date }) {
  if (!items) return null

  return (
    <section className="section card">
      <h2 className="section__title">Popular pages</h2>
      <PopularNote date={date} />
      {items.length === 0 && <p className="section__empty">No pages saved for these days.</p>}
      {items.length > 0 && (
        <table className="table">
          <thead>
            <tr>
              <th scope="col">Page</th>
              <th className="table__number" scope="col">
                Views
              </th>
              <th className="table__number" scope="col">
                Visitors
              </th>
            </tr>
          </thead>
          <tbody>
            {items.map((item, index) => (
              <tr key={index}>
                <td>
                  <ExternalLink href={`https://github.com${item.path}`}>{item.title}</ExternalLink>
                </td>
                <td className="table__number">{formatNumber(item.count)}</td>
                <td className="table__number">{formatNumber(item.uniques)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </section>
  )
}

export default PopularPages
