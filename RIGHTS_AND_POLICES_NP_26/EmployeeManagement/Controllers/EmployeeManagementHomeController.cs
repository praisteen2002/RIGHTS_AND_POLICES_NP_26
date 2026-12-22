using Employee_Management.Infrastructure;
using Employee_Management.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Employee_Management.Controllers
{
    /// <summary>
    /// The Home controller of Employee_Management, renamed for the Rights &amp; Policies app (which has its own HomeController):
    /// its pages are /EmployeeManagementHome/Privacy, /Status/{code} and /Error.
    /// </summary>
    [AllowAnonymous]
    public class EmployeeManagementHomeController : Controller
    {
        // The employee directory is the home page.
        public IActionResult Index() => RedirectToAction(nameof(EmployeesController.Index), "Employees");

        public IActionResult Privacy() => View();

        // Error pages are re-executed for any verb (including a failed POST), so they must not require a token.
        [IgnoreAntiforgeryToken]
        [ResponseCache(Duration = 0, Location = ResponseCacheLocation.None, NoStore = true)]
        public IActionResult Error() =>
            View(new ErrorViewModel { RequestId = HttpContext.Items[EpExceptionHandler.ReferenceKey] as string ?? HttpContext.TraceIdentifier });

        [IgnoreAntiforgeryToken]
        [ResponseCache(Duration = 0, Location = ResponseCacheLocation.None, NoStore = true)]
        public IActionResult Status(int id)
        {
            Response.StatusCode = id is >= 400 and <= 599 ? id : 404;
            return View(Response.StatusCode);
        }
    }
}
