using Microsoft.AspNetCore.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Rights_And_Polices.Models;

// Replaces Global.asax (Application_Start) and App_Start/RouteConfig.cs of the ASP.NET MVC 5 version.
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllersWithViews();
// Every data call goes to the CBT service with the signed-in user's token, taken from the request being answered.
builder.Services.AddHttpContextAccessor();
// Employee Management (migrated from Employee_Management): /Employees and /EmployeeProfile, data through the CBT service.
Employee_Management.EmployeeManagementSetup.AddEmployeeManagement(builder);

var app = builder.Build();

// Settings that were in Web.config <appSettings> are now under "AppSettings": appsettings.json, overridden by
// appsettings.Development.json in Development and by environment variables on a server (AppSettings__CbtServiceUrl).
AppConfig.Configuration = app.Configuration;
CbtService.Accessor = app.Services.GetRequiredService<Microsoft.AspNetCore.Http.IHttpContextAccessor>();

if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/Home/Error");
}

// Plain HTTP as before (the site is also opened from other computers on the LAN; see publish-lan.ps1).
Employee_Management.EmployeeManagementSetup.UseEmployeeManagementPages(app);
app.UseRouting();
Employee_Management.EmployeeManagementSetup.UseEmployeeManagementSecurity(app);

// Content/rp.css and Scripts/rp-app.js are served from wwwroot under the same URLs as before.
app.MapStaticAssets();

// Same route as RouteConfig: {controller}/{action}/{id}, Home/Index by default.
app.MapControllerRoute(
    name: "default",
    pattern: "{controller=Home}/{action=Index}/{id?}")
    .WithStaticAssets();

app.Run();
