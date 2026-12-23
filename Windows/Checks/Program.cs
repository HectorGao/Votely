using System;
using System.IO;
using Votely;

var folder = Directory.CreateTempSubdirectory("VotelyChecks");
CoreChecks.Run(folder.FullName, Console.WriteLine);
