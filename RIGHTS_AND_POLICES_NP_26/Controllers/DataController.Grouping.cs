using Microsoft.AspNetCore.Mvc;
using Rights_And_Polices.Models;

namespace Rights_And_Polices.Controllers
{
    /// <summary>
    /// Hierarchy and Attribute Grouping (Scripts/rp-grouping.js). Same checks as the rest of Data/ (CBT sign-in, app header on POSTs); every
    /// read and write goes through the CBT service (Models/GroupingStore.cs). A refusal is answered like the Attribute screens do: {error, errors}.
    /// </summary>
    public partial class DataController
    {
        /// <summary>All groupings, one list (the source's GET api/groupings): {items, total, page, pageSize}.</summary>
        [HttpGet]
        public ActionResult Groupings(int page = 1, int pageSize = 1000)
        {
            return At(() => GroupingStore.List(page, pageSize));
        }

        /// <summary>The Update button: rows, deleted ids and both orders, saved in one transaction (the source's POST api/groupings/save).</summary>
        [HttpPost]
        public ActionResult GroupingsSave()
        {
            var dto = Body<GroupingSaveDto>();
            return At(() => GroupingStore.Save(dto));
        }
    }
}
