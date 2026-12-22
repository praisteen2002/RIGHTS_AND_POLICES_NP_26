using System.Diagnostics;
using Microsoft.AspNetCore.Mvc;
using Rights_And_Polices.Models;

namespace Rights_And_Polices.Controllers
{
    public class HomeController : Controller
    {
        // The Rights & Policies console is a single page; client-side routes live after the "#".
        public ActionResult Index()
        {
            return View();
        }

        /// <summary>Error page outside Development (the IIS error page did this in the .NET Framework version).</summary>
        [ResponseCache(Duration = 0, Location = ResponseCacheLocation.None, NoStore = true)]
        public ActionResult Error()
        {
            return View(new ErrorViewModel { RequestId = Activity.Current?.Id ?? HttpContext.TraceIdentifier });
        }
    }
}
